# CLAUDE.md – NextEvv Prototype (Health Cloud)

## Developer
- Abuzar – Health Cloud

## Project setup
- Salesforce DX project: NextEvv-Prototype
- Org alias: `hcorg` (default org) – nexturninc-f.my.salesforce.com
- Only hcorg is connected. Do not use any other org.
- API version: 68.0

## Health Cloud – what we know so far
- The org uses the Home Health app.
- Patients are created as Person Accounts.
- A Person Account cannot be selected in a Contact's Account Name field.
- Family relationships use the custom junction object Patient_Relationship__c (Patient__c → Person Account, Contact__c → Contact, Roles__c, Relationship__c, Active__c) because AccountContactRelation is not available in hcorg. Access is granted by permission set HC_Family_Relationships.
- Operating Hours need Time Slots for each working day.
