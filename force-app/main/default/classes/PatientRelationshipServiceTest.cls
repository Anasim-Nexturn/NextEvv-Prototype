@IsTest
private class PatientRelationshipServiceTest {

    @TestSetup
    static void setup() {
        Id personRt = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
        insert new Account(FirstName = 'Test', LastName = 'Patient', RecordTypeId = personRt);
        insert new List<Contact>{
            new Contact(FirstName = 'Anna', LastName = 'Daughter'),
            new Contact(FirstName = 'Ben', LastName = 'Son')
        };
    }

    static Id patientId() {
        return [SELECT Id FROM Account WHERE IsPersonAccount = true AND LastName = 'Patient' LIMIT 1].Id;
    }

    static Id contactId(String lastName) {
        return [SELECT Id FROM Contact WHERE LastName = :lastName LIMIT 1].Id;
    }

    static Patient_Relationship__c rel(Id contact, String roles) {
        return new Patient_Relationship__c(Patient__c = patientId(), Contact__c = contact,
            Relationship__c = 'Daughter', Roles__c = roles, Active__c = true);
    }

    @IsTest
    static void allowsDifferentContactsWithDifferentRoles() {
        Test.startTest();
        insert new List<Patient_Relationship__c>{
            rel(contactId('Daughter'), 'Responsible Party;Emergency Contact'),
            rel(contactId('Son'), 'Emergency Contact')
        };
        Test.stopTest();
        Assert.areEqual(2, [SELECT COUNT() FROM Patient_Relationship__c]);
    }

    @IsTest
    static void blocksSameContactTwice() {
        insert rel(contactId('Daughter'), 'Family Member');
        Test.startTest();
        Database.SaveResult sr = Database.insert(rel(contactId('Daughter'), 'Emergency Contact'), false);
        Test.stopTest();
        Assert.isFalse(sr.isSuccess());
        Assert.isTrue(sr.getErrors()[0].getMessage().contains('already linked'));
    }

    @IsTest
    static void blocksDifferentContactWithSameName() {
        insert rel(contactId('Daughter'), 'Family Member');
        Contact sameName = new Contact(FirstName = 'Anna', LastName = 'Daughter');
        insert sameName;
        Test.startTest();
        Database.SaveResult sr = Database.insert(rel(sameName.Id, 'Emergency Contact'), false);
        Test.stopTest();
        Assert.isFalse(sr.isSuccess());
        Assert.isTrue(sr.getErrors()[0].getMessage().contains('Anna Daughter is already linked'));
    }

    @IsTest
    static void blocksSecondResponsibleParty() {
        insert rel(contactId('Daughter'), 'Responsible Party');
        Test.startTest();
        Database.SaveResult sr = Database.insert(rel(contactId('Son'), 'Responsible Party'), false);
        Test.stopTest();
        Assert.isFalse(sr.isSuccess());
        Assert.isTrue(sr.getErrors()[0].getMessage().contains('already has an active Responsible Party'));
    }

    @IsTest
    static void blocksTwoResponsiblePartiesInOneSave() {
        Test.startTest();
        List<Database.SaveResult> results = Database.insert(new List<Patient_Relationship__c>{
            rel(contactId('Daughter'), 'Responsible Party'),
            rel(contactId('Son'), 'Responsible Party')
        }, false);
        Test.stopTest();
        Assert.isTrue(results[0].isSuccess());
        Assert.isFalse(results[1].isSuccess());
    }

    @IsTest
    static void inactiveLinksDoNotCount() {
        Patient_Relationship__c old = rel(contactId('Daughter'), 'Responsible Party');
        old.Active__c = false;
        insert old;
        Test.startTest();
        insert rel(contactId('Son'), 'Responsible Party');
        insert rel(contactId('Daughter'), 'Family Member');
        Test.stopTest();
        Assert.areEqual(3, [SELECT COUNT() FROM Patient_Relationship__c]);
    }

    @IsTest
    static void updateToResponsiblePartyIsChecked() {
        insert rel(contactId('Daughter'), 'Responsible Party');
        Patient_Relationship__c son = rel(contactId('Son'), 'Emergency Contact');
        insert son;
        son.Roles__c = 'Emergency Contact;Responsible Party';
        Test.startTest();
        Database.SaveResult sr = Database.update(son, false);
        Test.stopTest();
        Assert.isFalse(sr.isSuccess());
    }
}
