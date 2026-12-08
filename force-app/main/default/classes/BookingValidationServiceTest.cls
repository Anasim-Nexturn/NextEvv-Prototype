@IsTest
private class BookingValidationServiceTest {

    // ---------- pure logic ----------
    @IsTest
    static void checkUnits_blocksOnlyWhenUnitsRunOut() {
        System.assertEquals(null, BookingValidationService.checkUnits(10, 8, 2), '2 of 2 remaining fits');
        System.assertNotEquals(null, BookingValidationService.checkUnits(10, 8, 3), '3 needed, 2 remaining');
        System.assertNotEquals(null, BookingValidationService.checkUnits(null, 0, 1), 'no authorized units recorded');
    }

    @IsTest
    static void overlaps_detectsOnlyRealOverlaps() {
        Datetime nine = Datetime.newInstance(2030, 1, 7, 9, 0, 0);
        System.assert(BookingValidationService.overlaps(nine, nine.addHours(2), nine.addHours(1), nine.addHours(3)));
        System.assert(!BookingValidationService.overlaps(nine, nine.addHours(2), nine.addHours(2), nine.addHours(3)), 'back-to-back is fine');
    }

    @IsTest
    static void gap_blocksBackToBackButAllowsAfterGap() {
        Datetime five = Datetime.newInstance(2030, 1, 7, 5, 0, 0);
        // booked 5-6; a 6-7 visit is too close with a 30-minute gap, 6:30-7:30 is fine
        System.assert(BookingValidationService.overlapsWithGap(five.addHours(1), five.addHours(2), five, five.addHours(1), 30));
        System.assert(!BookingValidationService.overlapsWithGap(five.addMinutes(90), five.addMinutes(150), five, five.addHours(1), 30));
        // and before: a visit ending 4:45 is too close to a 5:00 start
        System.assert(BookingValidationService.overlapsWithGap(five.addMinutes(-105), five.addMinutes(-15), five, five.addHours(1), 30));
        String msg = BookingValidationService.describeClash('SA-1', five.addHours(1), five.addHours(2), five, five.addHours(1), 30);
        System.assert(msg.contains('30-minute gap') && msg.contains('free again'), msg);
        System.assert(BookingValidationService.visitGapMinutes() >= 0);
    }

    @IsTest
    static void hoursOf_usesTimesThenDuration() {
        Datetime nine = Datetime.newInstance(2030, 1, 7, 9, 0, 0);
        System.assertEquals(2.00, BookingValidationService.hoursOf(nine, nine.addHours(2), null, null));
        System.assertEquals(1.50, BookingValidationService.hoursOf(null, null, 90, 'Minutes'));
    }

    // ---------- with records ----------
    @IsTest
    static void doubleBooking_isBlocked() {
        Id accountId = makeAccount();
        Id resourceId = makeCaregiver();
        Datetime start = Datetime.newInstance(Date.today().addDays(14), Time.newInstance(9, 0, 0, 0));
        ServiceAppointment first = makeVisit(accountId, start, start.addHours(2));
        ServiceAppointment second = makeVisit(accountId, start.addHours(1), start.addHours(3));
        insert new List<ServiceAppointment>{ first, second };
        insert new AssignedResource(ServiceAppointmentId = first.Id, ServiceResourceId = resourceId);

        Test.startTest();
        Database.SaveResult result = Database.insert(
            new AssignedResource(ServiceAppointmentId = second.Id, ServiceResourceId = resourceId), false);
        Test.stopTest();

        System.assert(!result.isSuccess(), 'second overlapping booking should be blocked');
        System.assert(result.getErrors()[0].getMessage().contains('Double booking'));
    }

    @IsTest
    static void backToBackVisit_isBlockedByGap() {
        Id accountId = makeAccount();
        Id resourceId = makeCaregiver();
        Datetime five = Datetime.newInstance(Date.today().addDays(14), Time.newInstance(5, 0, 0, 0));
        ServiceAppointment first = makeVisit(accountId, five, five.addHours(1));            // 5-6
        ServiceAppointment tooSoon = makeVisit(accountId, five.addHours(1), five.addHours(2)); // 6-7
        ServiceAppointment later = makeVisit(accountId, five.addMinutes(90), five.addMinutes(150)); // 6:30-7:30
        insert new List<ServiceAppointment>{ first, tooSoon, later };
        insert new AssignedResource(ServiceAppointmentId = first.Id, ServiceResourceId = resourceId);

        Test.startTest();
        Database.SaveResult blocked = Database.insert(new AssignedResource(ServiceAppointmentId = tooSoon.Id, ServiceResourceId = resourceId), false);
        Database.SaveResult allowed = Database.insert(new AssignedResource(ServiceAppointmentId = later.Id, ServiceResourceId = resourceId), false);
        Test.stopTest();

        System.assert(!blocked.isSuccess(), '6:00 start right after a 6:00 finish needs the gap');
        System.assert(blocked.getErrors()[0].getMessage().contains('gap'), blocked.getErrors()[0].getMessage());
        System.assert(allowed.isSuccess(), allowed.isSuccess() ? '' : allowed.getErrors()[0].getMessage());
    }

    @IsTest
    static void overtime_warnsOnlyFromTheVisitThatPassesForty() {
        Id accountId = makeAccount();
        Id resourceId = makeCaregiver();
        Date monday = BookingValidationService.weekStartOf(Date.today().addDays(21));
        List<ServiceAppointment> visits = new List<ServiceAppointment>();
        for (Integer i = 0; i < 5; i++) { // Mon-Fri, 9 hrs each = 45 hrs
            Datetime s = Datetime.newInstance(monday.addDays(i), Time.newInstance(8, 0, 0, 0));
            visits.add(makeVisit(accountId, s, s.addHours(9)));
        }
        insert visits;
        List<AssignedResource> assignments = new List<AssignedResource>();
        for (ServiceAppointment v : visits) {
            assignments.add(new AssignedResource(ServiceAppointmentId = v.Id, ServiceResourceId = resourceId));
        }

        Test.startTest();
        BookingValidationService.overtimeConfirmed = true; // as if "Assign anyway" was chosen
        insert assignments;
        BookingValidationService.overtimeConfirmed = false;
        Map<Id, ServiceAppointment> after = new Map<Id, ServiceAppointment>(
            [SELECT Id, Overtime_Flag__c, Overtime_Warning__c, Units_Required__c FROM ServiceAppointment WHERE Id IN :visits]);
        // removing Monday brings the week back to 36 hrs, so Friday's warning must clear
        delete assignments[0];
        Test.stopTest();

        for (Integer i = 0; i < 4; i++) {
            System.assertEquals(false, after.get(visits[i].Id).Overtime_Flag__c, 'Mon-Thu total 36 hrs: no warning');
            System.assertEquals(9.00, after.get(visits[i].Id).Units_Required__c, 'units default to scheduled hours');
        }
        ServiceAppointment friday = after.get(visits[4].Id);
        System.assertEquals(true, friday.Overtime_Flag__c, 'Friday takes the week to 45 hrs');
        System.assert(friday.Overtime_Warning__c.contains('45.0 hrs') && friday.Overtime_Warning__c.contains('5.0 hrs of this visit'),
            friday.Overtime_Warning__c);

        ServiceAppointment fridayAfterRemoval = [SELECT Overtime_Flag__c, Overtime_Warning__c FROM ServiceAppointment WHERE Id = :visits[4].Id];
        System.assertEquals(false, fridayAfterRemoval.Overtime_Flag__c, 'week is back to 36 hrs');
        System.assertEquals(null, fridayAfterRemoval.Overtime_Warning__c);
    }

    @IsTest
    static void unconfirmedOvertime_isStoppedWithWeeklyLimitMessage() {
        Id accountId = makeAccount();
        Id resourceId = makeCaregiver();
        Date monday = BookingValidationService.weekStartOf(Date.today().addDays(28));
        List<ServiceAppointment> visits = new List<ServiceAppointment>();
        for (Integer i = 0; i < 5; i++) {
            Datetime s = Datetime.newInstance(monday.addDays(i), Time.newInstance(8, 0, 0, 0));
            visits.add(makeVisit(accountId, s, s.addHours(9)));
        }
        insert visits;
        List<AssignedResource> monToThu = new List<AssignedResource>();
        for (Integer i = 0; i < 4; i++) {
            monToThu.add(new AssignedResource(ServiceAppointmentId = visits[i].Id, ServiceResourceId = resourceId));
        }
        insert monToThu; // 36 hrs: fine

        Test.startTest();
        Database.SaveResult friday = Database.insert(
            new AssignedResource(ServiceAppointmentId = visits[4].Id, ServiceResourceId = resourceId), false);
        // same form, "Overtime Acknowledged" ticked, Save again
        Database.SaveResult acknowledged = Database.insert(new AssignedResource(
            ServiceAppointmentId = visits[4].Id, ServiceResourceId = resourceId, Overtime_Acknowledged__c = true), false);
        Test.stopTest();

        System.assert(!friday.isSuccess(), 'standard form must stop the 45-hr booking');
        String msg = friday.getErrors()[0].getMessage();
        System.assert(msg.contains('Weekly limit reached') && msg.contains('36.0 hrs') && msg.contains('45.0 hrs')
            && msg.contains('Overtime Acknowledged'), msg);
        System.assert(acknowledged.isSuccess(), acknowledged.isSuccess() ? '' : acknowledged.getErrors()[0].getMessage());
        System.assertEquals(true, [SELECT Overtime_Flag__c FROM ServiceAppointment WHERE Id = :visits[4].Id].Overtime_Flag__c);
    }

    @IsTest
    static void weekStartOf_isMonday() {
        System.assertEquals(Date.newInstance(2026, 11, 30), BookingValidationService.weekStartOf(Date.newInstance(2026, 12, 4)));
        System.assertEquals(Date.newInstance(2026, 11, 30), BookingValidationService.weekStartOf(Date.newInstance(2026, 11, 30)));
    }

    // ---------- helpers ----------
    // Field Service only allows an assignment when the caregiver is a member of the visit's territory.
    private static Id territoryId;

    private static Id makeTerritory() {
        if (territoryId == null) {
            OperatingHours hours = new OperatingHours(Name = 'Test Hours', TimeZone = UserInfo.getTimeZone().getID());
            insert hours;
            ServiceTerritory st = new ServiceTerritory(Name = 'Test Territory', OperatingHoursId = hours.Id, IsActive = true);
            insert st;
            territoryId = st.Id;
        }
        return territoryId;
    }

    private static Id makeAccount() {
        Account a = new Account(Name = 'Test Client');
        insert a;
        return a.Id;
    }

    private static Id makeCaregiver() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
        String unique = String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        User u = new User(
            Alias = 'cg' + unique.left(5), Email = 'caregiver' + unique + '@example.com',
            Username = 'caregiver' + unique + '@hwcg.test', LastName = 'Caregiver',
            ProfileId = p.Id, TimeZoneSidKey = UserInfo.getTimeZone().getID(),
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'
        );
        insert u;
        ServiceResource sr = new ServiceResource(Name = 'Test Caregiver', RelatedRecordId = u.Id, IsActive = true, ResourceType = 'T');
        insert sr;
        insert new ServiceTerritoryMember(
            ServiceTerritoryId = makeTerritory(),
            ServiceResourceId = sr.Id,
            TerritoryType = 'P',
            EffectiveStartDate = Datetime.now().addDays(-1)
        );
        return sr.Id;
    }

    private static ServiceAppointment makeVisit(Id accountId, Datetime startTime, Datetime endTime) {
        return new ServiceAppointment(
            ParentRecordId = accountId,
            ServiceTerritoryId = makeTerritory(),
            EarliestStartTime = startTime.addHours(-2),
            DueDate = endTime.addHours(2),
            SchedStartTime = startTime,
            SchedEndTime = endTime,
            Duration = BookingValidationService.hoursOf(startTime, endTime, null, null),
            DurationType = 'Hours'
        );
    }
}