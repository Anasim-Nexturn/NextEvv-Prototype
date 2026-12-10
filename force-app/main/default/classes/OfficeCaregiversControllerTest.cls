@IsTest
private class OfficeCaregiversControllerTest {

    @IsTest
    static void listsCaregiversWithCertificationsAndLeave() {
        Account office = new Account(Name = 'Test Office');
        insert office;
        OperatingHours hours = new OperatingHours(Name = 'Test Hours', TimeZone = 'America/Phoenix');
        insert hours;
        ServiceTerritory territory = new ServiceTerritory(Name = 'Test Territory', OperatingHoursId = hours.Id,
            IsActive = true, Office__c = office.Id);
        insert territory;
        ServiceResource caregiver = new ServiceResource(Name = 'Test Caregiver', RelatedRecordId = UserInfo.getUserId(),
            ResourceType = 'T', IsActive = true);
        insert caregiver;
        insert new ServiceTerritoryMember(ServiceResourceId = caregiver.Id, ServiceTerritoryId = territory.Id,
            TerritoryType = 'P', EffectiveStartDate = System.now().addDays(-10));

        Id cna = [SELECT Id FROM Skill WHERE MasterLabel = 'CNA Certification' LIMIT 1].Id;
        insert new ServiceResourceSkill(ServiceResourceId = caregiver.Id, SkillId = cna,
            EffectiveStartDate = System.now().addDays(-400), EffectiveEndDate = System.now().addDays(-5));
        insert new ResourceAbsence(ResourceId = caregiver.Id, Type = 'Vacation',
            Start = System.now().addDays(2), End = System.now().addDays(4));

        Test.startTest();
        List<OfficeCaregiversController.Caregiver> result = OfficeCaregiversController.getCaregivers(office.Id);
        Test.stopTest();

        Assert.areEqual(1, result.size());
        Assert.areEqual('Test Caregiver', result[0].name);
        Assert.areEqual('Primary', result[0].membership);
        Assert.isTrue(result[0].hasExpired);
        Assert.isTrue(result[0].certifications.startsWith('CNA – EXPIRED'));
        Assert.isTrue(result[0].status.startsWith('Vacation'));
    }

    @IsTest
    static void officeWithoutTerritoriesReturnsEmptyList() {
        Account office = new Account(Name = 'Empty Office');
        insert office;
        Assert.areEqual(0, OfficeCaregiversController.getCaregivers(office.Id).size());
    }
}
