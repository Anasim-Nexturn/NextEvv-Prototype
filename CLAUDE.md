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
- Account record types: Person Account (patients); Franchisor, Franchise and Office (HWCG network, business accounts); Business Account and Payer (other developers).
- New custom fields need field access through a permission set. The System Administrator profile alone does not see them, and Apex queries fail with "No such column".

## Add Family Member (HWCG step 1, #28)
- The Add Family Member button (quick action) on the patient page runs the screen flow Add_Family_Member. It creates the Contact and the Patient_Relationship__c together, and undoes both if the save fails.
- The patient page has a Family Members tab; the Contact layout has a Patients related list.
- Rules in PatientRelationshipService (trigger PatientRelationshipTrigger):
  - A person can have only one active link per patient (same contact or same full name).
  - A patient can have only one active Responsible Party.
  - Tests: PatientRelationshipServiceTest.
- Demo data: scripts/apex/hwcg-family-demo-data.apex (Mary Johnson, Shawna Green, Isabella Diaz).
- Users need permission set HC_Family_Relationships; the System Administrator profile alone has no field access. Assigned to Abuzar, Shalu and Gaurav.
- Open issue: AccountContactRelation returns "not supported" even though Contacts to Multiple Accounts is enabled, so the standard Household model is blocked. This needs a Salesforce Support case.

## Caregiver & Scheduling demo (HWCG step 8)
- Uses only dedicated HWCG demo caregivers (Maria Santos, James Carter, Linda Ortiz; usernames *.hwcg.demo@example.com) with Phoenix Territory as primary. Do not change other caregivers' territories: other developers use them in Home Health San Francisco Territory.
- Field Service only schedules caregivers who have FSL_Resource_License + FSL_Resource_Permissions, and it ignores secondary territory memberships.
- Visit type "HWCG Personal Care Visit" needs Personal Care + CNA Certification. An expired CNA (ServiceResourceSkill.EffectiveEndDate) blocks scheduling.
- Patient Dorothy Hayes: preferred caregiver Maria Santos (ResourcePreference), visits on 15 Dec and 22 Dec; Maria is on vacation 21–23 Dec, so James Carter is the backup.
- Test with Get Candidates (/apex/FSL__GetCandidates?id=<visit id>) and choose "Home Health Default Scheduling Policy". The default Customer First policy has no preferred-caregiver goal.
- The patient Home Visits tab (healthcloud:homeHealthPatientVisitTab) shows only scheduled visits, so Dorothy's unscheduled visits SA-0022 and SA-0023 appear there only after they are booked.
- GPS route optimization (#1) needs the paid Field Service optimization add-on; not built.
- Scripts: scripts/apex/hwcg-scheduling-users.apex (run first), then scripts/apex/hwcg-scheduling-setup.apex.

## HWCG office page
- Office, Franchise and Franchisor accounts use HWCG_Organization_Page in the Home Health app (record-type assignments for the Admin, Standard and StandardAul profiles); patients keep Home_Health_Account_Record_Page.
- ServiceTerritory.Office__c links a territory to its office. The Caregivers tab (LWC officeCaregivers, Apex OfficeCaregiversController) lists that territory's members with CNA/HHA expiry and upcoming leave, with dates in the office time zone.
- Users need permission set HWCG_Franchise_Network (field access to Office__c); without it the Caregivers tab shows an error. Assigned to Abuzar, Shalu and Gaurav.
