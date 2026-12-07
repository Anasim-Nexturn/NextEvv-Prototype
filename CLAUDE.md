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
- Family members are linked to the patient through Related Contacts (AccountContactRelation).
- "Contacts to Multiple Accounts" is already enabled in the org.
- Operating Hours need Time Slots for each working day.
