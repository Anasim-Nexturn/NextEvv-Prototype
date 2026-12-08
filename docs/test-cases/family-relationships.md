# Test Cases – Family Relationships (Patient_Relationship__c)

**Org:** hcorg  
**Feature:** Custom junction object `Patient_Relationship__c` linking patients (Person Accounts) to Contacts, used because AccountContactRelation is not available in hcorg.  
**Permission set:** `HC_Family_Relationships`

| ID | Scenario | Steps | Expected result | Pass/Fail |
|----|----------|-------|-----------------|-----------|
| TC-01 | Object and fields exist | 1. Setup → Object Manager → search "Patient Relationship".<br>2. Open Fields & Relationships. | Object `Patient_Relationship__c` exists with Name auto-number `PR-{0000}` and fields Patient__c, Contact__c, Roles__c, Relationship__c, Active__c. Each field has a Description and Help Text. | Pass |
| TC-02 | Permission set assigned | 1. Setup → Permission Sets → HC Family Relationships.<br>2. Open Manage Assignments. | The user abuzar.nasimhcn@nexturn.com is assigned. The permission set grants Create, Read, Edit, Delete, View All and Modify All on the object, plus read/edit on all five fields. | Pass |
| TC-03 | Roles picklist values | 1. Object Manager → Patient Relationship → Fields → Roles.<br>2. Review the values. | It is a multi-select picklist with Responsible Party, Emergency Contact, Power of Attorney and Family Member. Values are restricted. | Pass |
| TC-04 | Relationship picklist values | 1. Object Manager → Patient Relationship → Fields → Relationship.<br>2. Review the values. | It is a picklist with Daughter, Son, Spouse, Sibling, Parent, Friend and Other. Values are restricted. | Pass |
| TC-05 | Multiple roles on one record | 1. Create a Patient Relationship for patient Mary Johnson and contact Sarah Johnson.<br>2. Select Roles Responsible Party and Emergency Contact, with Relationship Daughter.<br>3. Save and view the record. | The record saves, and Roles shows both Responsible Party and Emergency Contact (stored as `Responsible Party;Emergency Contact`). | |
| TC-06 | Active defaults to true | 1. Click New Patient Relationship.<br>2. Check the Active checkbox before entering anything.<br>3. Save the record without changing Active. | Active is checked by default and stays true after saving. | |
| TC-07 | Patient lookup accepts only Person Accounts | 1. Create a Patient Relationship.<br>2. In Patient, search for a business account (not a Person Account).<br>3. Try to save with that account. | The business account doesn't appear in lookup results. If it is entered anyway (for example through the API), the save fails with "Patient must be a Person Account." | |
| TC-08 | Multiple family members per patient | 1. Create a Patient Relationship for Mary Johnson with contact Sarah Johnson.<br>2. Create another for Mary Johnson with a different contact (for example, Relationship Son).<br>3. Open Mary Johnson's record. | Both records save, and both contacts are listed for Mary Johnson. | |
| TC-09 | Visible on the patient page | 1. Open the Person Account Mary Johnson.<br>2. Find the Related tab or related lists. | The "Family & Contacts" related list appears and shows the patient's Patient Relationship records. Precondition: the related list must be added to the Person Account page layout or Lightning record page. | |
| TC-10 | No access without the permission set | 1. Log in as (or impersonate) a user without HC_Family_Relationships whose profile has no access to the object.<br>2. Search for Patient Relationships, open the "All" list view and open a patient record. | The user can't see the object, its records, its list view or the "Family & Contacts" related list. | |
