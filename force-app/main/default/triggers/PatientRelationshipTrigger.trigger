trigger PatientRelationshipTrigger on Patient_Relationship__c (before insert, before update) {
    PatientRelationshipService.validate(Trigger.new);
}
