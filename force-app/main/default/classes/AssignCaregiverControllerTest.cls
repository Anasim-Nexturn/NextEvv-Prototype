@IsTest
private class AssignCaregiverControllerTest {

    // Alex has Mon-Thu 9 hrs (36 hrs); Friday's 9-hr visit would make 45 -> overtime warning.
    // Sam has nothing booked -> available. Pat is busy at the same time on Friday -> not selectable.
    @IsTest
    static void listsCaregiversAndWarnsBeforeOvertime() {
        Fixture f = new Fixture();

        Test.startTest();
        AssignCaregiverController.Context ctx = AssignCaregiverController.getContext(f.friday.Id);
        Test.stopTest();

        System.assertEquals(null, ctx.problem);
        System.assertEquals(9.00, ctx.visitHours);
        Map<Id, AssignCaregiverController.Candidate> byId = new Map<Id, AssignCaregiverController.Candidate>();
        for (AssignCaregiverController.Candidate c : ctx.candidates) {
            byId.put(c.resourceId, c);
        }
        System.assertEquals('available', byId.get(f.sam).status);
        System.assertEquals('overtime', byId.get(f.alex).status);
        System.assertEquals(36.0, byId.get(f.alex).weekHours);
        System.assertEquals(45.0, byId.get(f.alex).hoursAfter);
        System.assert(byId.get(f.alex).note.contains('Weekly limit reached'), byId.get(f.alex).note);
        System.assertEquals('busy', byId.get(f.pat).status);
        System.assertEquals(false, byId.get(f.pat).selectable);
        System.assertEquals(f.sam, ctx.candidates[0].resourceId, 'available caregivers are listed first');
    }

    @IsTest
    static void overtimeNeedsConfirmationThenSaves() {
        Fixture f = new Fixture();

        Test.startTest();
        try {
            AssignCaregiverController.assign(f.friday.Id, f.alex, false);
            System.assert(false, 'expected the overtime warning');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Weekly limit reached'), e.getMessage());
        }
        String result = AssignCaregiverController.assign(f.friday.Id, f.alex, true);
        Test.stopTest();

        System.assertEquals('overtime', result);
        ServiceAppointment friday = [SELECT Overtime_Flag__c FROM ServiceAppointment WHERE Id = :f.friday.Id];
        System.assertEquals(true, friday.Overtime_Flag__c);
    }

    @IsTest
    static void busyCaregiverIsRejectedByTheBookingRules() {
        Fixture f = new Fixture();
        Test.startTest();
        try {
            AssignCaregiverController.assign(f.friday.Id, f.pat, false);
            System.assert(false, 'expected the double booking error');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Double booking'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void visitWithoutTimesExplainsTheProblem() {
        Fixture f = new Fixture();
        ServiceAppointment noTimes = new ServiceAppointment(ParentRecordId = f.clientId, ServiceTerritoryId = f.territoryId,
            EarliestStartTime = Datetime.now(), DueDate = Datetime.now().addDays(1), Duration = 1, DurationType = 'Hours');
        insert noTimes;
        AssignCaregiverController.Context ctx = AssignCaregiverController.getContext(noTimes.Id);
        System.assert(ctx.problem != null && ctx.problem.contains('Scheduled Start'));
    }

    private class Fixture {
        Id territoryId;
        Id clientId;
        Id alex;
        Id sam;
        Id pat;
        ServiceAppointment friday;

        Fixture() {
            OperatingHours hours = new OperatingHours(Name = 'Test Hours', TimeZone = UserInfo.getTimeZone().getID());
            insert hours;
            ServiceTerritory territory = new ServiceTerritory(Name = 'Test Territory', OperatingHoursId = hours.Id, IsActive = true);
            insert territory;
            territoryId = territory.Id;
            Account client = new Account(Name = 'Test Client');
            insert client;
            clientId = client.Id;
            alex = caregiver('Alex Test');
            sam = caregiver('Sam Test');
            pat = caregiver('Pat Test');

            Date monday = BookingValidationService.weekStartOf(Date.today().addDays(21));
            List<ServiceAppointment> week = new List<ServiceAppointment>();
            for (Integer i = 0; i < 4; i++) {
                week.add(visit(Datetime.newInstance(monday.addDays(i), Time.newInstance(8, 0, 0, 0)), 9));
            }
            ServiceAppointment patsFriday = visit(Datetime.newInstance(monday.addDays(4), Time.newInstance(10, 0, 0, 0)), 2);
            friday = visit(Datetime.newInstance(monday.addDays(4), Time.newInstance(8, 0, 0, 0)), 9);
            List<ServiceAppointment> all = new List<ServiceAppointment>(week);
            all.add(patsFriday);
            all.add(friday);
            insert all;

            List<AssignedResource> assignments = new List<AssignedResource>();
            for (ServiceAppointment v : week) {
                assignments.add(new AssignedResource(ServiceAppointmentId = v.Id, ServiceResourceId = alex));
            }
            assignments.add(new AssignedResource(ServiceAppointmentId = patsFriday.Id, ServiceResourceId = pat));
            insert assignments;
        }

        ServiceAppointment visit(Datetime startAt, Integer hrs) {
            return new ServiceAppointment(ParentRecordId = clientId, ServiceTerritoryId = territoryId,
                EarliestStartTime = startAt.addHours(-2), DueDate = startAt.addHours(hrs + 2),
                SchedStartTime = startAt, SchedEndTime = startAt.addHours(hrs), Duration = hrs, DurationType = 'Hours');
        }

        Id caregiver(String name) {
            Profile p = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1];
            String unique = String.valueOf(Crypto.getRandomInteger()).replace('-', '');
            User u = new User(Alias = 'cg' + unique.left(5), Email = 'cg' + unique + '@example.com',
                Username = 'cg' + unique + '@hwcg.test', LastName = name, ProfileId = p.Id,
                TimeZoneSidKey = UserInfo.getTimeZone().getID(), LocaleSidKey = 'en_US',
                EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
            insert u;
            ServiceResource sr = new ServiceResource(Name = name, RelatedRecordId = u.Id, IsActive = true, ResourceType = 'T');
            insert sr;
            insert new ServiceTerritoryMember(ServiceTerritoryId = territoryId, ServiceResourceId = sr.Id,
                TerritoryType = 'P', EffectiveStartDate = Datetime.now().addDays(-1));
            return sr.Id;
        }
    }
}