@IsTest
private class CaregiverAvailabilityControllerTest {

    @IsTest
    static void mondayOf_returnsMondayOfTheWeek() {
        // 26 Nov 2026 is a Thursday; its Monday is 23 Nov 2026
        System.assertEquals(Date.newInstance(2026, 11, 23), CaregiverAvailabilityController.mondayOf(Date.newInstance(2026, 11, 26)));
        System.assertEquals(Date.newInstance(2026, 11, 23), CaregiverAvailabilityController.mondayOf(Date.newInstance(2026, 11, 23)));
        System.assertEquals(Date.newInstance(2026, 11, 23), CaregiverAvailabilityController.mondayOf(Date.newInstance(2026, 11, 29)));
    }

    @IsTest
    static void weekBoard_showsBookingsAndFreeBusy() {
        OperatingHours hours = new OperatingHours(Name = 'Test Hours', TimeZone = UserInfo.getTimeZone().getID());
        insert hours;
        ServiceTerritory territory = new ServiceTerritory(Name = 'Test Territory', OperatingHoursId = hours.Id, IsActive = true);
        insert territory;
        Id busyId = makeCaregiver('Busy Caregiver', territory.Id);
        Id freeId = makeCaregiver('Free Caregiver', territory.Id);

        Account client = new Account(Name = 'Test Client');
        insert client;
        Date monday = CaregiverAvailabilityController.mondayOf(Date.today().addDays(21));
        Datetime start = Datetime.newInstance(monday.addDays(2), Time.newInstance(5, 0, 0, 0)); // Wednesday 5-7 am
        ServiceAppointment visit = new ServiceAppointment(
            ParentRecordId = client.Id, ServiceTerritoryId = territory.Id,
            EarliestStartTime = start.addHours(-2), DueDate = start.addHours(4),
            SchedStartTime = start, SchedEndTime = start.addHours(2),
            Duration = 2, DurationType = 'Hours', Subject = 'Morning care');
        insert visit;
        insert new AssignedResource(ServiceAppointmentId = visit.Id, ServiceResourceId = busyId);

        Test.startTest();
        CaregiverAvailabilityController.WeekView view = CaregiverAvailabilityController.getWeek(
            territory.Id, String.valueOf(monday), String.valueOf(monday.addDays(2)), '05:30', '06:00');
        List<CaregiverAvailabilityController.Option> territories = CaregiverAvailabilityController.getTerritories();
        Test.stopTest();

        System.assert(!territories.isEmpty());
        System.assertEquals(7, view.days.size());
        System.assertEquals(2, view.rows.size(), 'both caregivers are listed, even the one with nothing booked');
        System.assertEquals(1, view.busyCount);
        System.assertEquals(1, view.freeCount);
        for (CaregiverAvailabilityController.Row row : view.rows) {
            if (row.resourceId == busyId) {
                System.assertEquals('busy', row.checkStatus);
                System.assertEquals(1, row.cells[2].slots.size(), 'visit shows on Wednesday');
                System.assertEquals(2.0, row.weekHours);
            } else {
                System.assertEquals(freeId, row.resourceId);
                System.assertEquals('free', row.checkStatus);
                System.assertEquals(0.0, row.weekHours);
            }
        }
    }

    @IsTest
    static void invalidWindow_isRejected() {
        try {
            CaregiverAvailabilityController.getWeek(null, null, String.valueOf(Date.today()), '10:00', '09:00');
            System.assert(false, 'expected an error');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    private static Id makeCaregiver(String name, Id territoryId) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
        String unique = String.valueOf(Crypto.getRandomInteger()).replace('-', '');
        User u = new User(
            Alias = 'cg' + unique.left(5), Email = 'cg' + unique + '@example.com',
            Username = 'cg' + unique + '@hwcg.test', LastName = name,
            ProfileId = p.Id, TimeZoneSidKey = UserInfo.getTimeZone().getID(),
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        insert u;
        ServiceResource sr = new ServiceResource(Name = name, RelatedRecordId = u.Id, IsActive = true, ResourceType = 'T');
        insert sr;
        insert new ServiceTerritoryMember(ServiceTerritoryId = territoryId, ServiceResourceId = sr.Id,
            TerritoryType = 'P', EffectiveStartDate = Datetime.now().addDays(-1));
        return sr.Id;
    }
}