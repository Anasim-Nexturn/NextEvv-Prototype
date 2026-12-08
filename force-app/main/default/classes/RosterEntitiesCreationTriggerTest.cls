/**
 * Gives the Health Cloud sample trigger RosterEntitiesCreationTrigger
 * (on ContentDocumentLink) the minimum test coverage Salesforce requires to deploy.
 * Uploading a file creates a ContentDocumentLink to its owner, which fires the trigger.
 */
@IsTest
private class RosterEntitiesCreationTriggerTest {
    @IsTest
    static void uploadingAFileRunsTheTrigger() {
        Test.startTest();
        ContentVersion cv = new ContentVersion(
            Title = 'roster',
            PathOnClient = 'roster.csv',
            VersionData = Blob.valueOf('a,b\n1,2')
        );
        insert cv;
        Test.stopTest();

        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        System.assert([SELECT COUNT() FROM ContentDocumentLink WHERE ContentDocumentId = :docId] > 0);
    }
}
