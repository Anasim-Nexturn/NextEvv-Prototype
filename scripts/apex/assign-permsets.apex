// Assigns the old org's permission sets to the user running this script (you).
// Run:  sf apex run --file scripts/apex/assign-permsets.apex --target-org newHomeHealth
// Safe to run more than once: anything already assigned is skipped.

Set<String> labels = new Set<String>{
    'Action Plans', 'Agent Access (AEA)', 'Billing Admin', 'Billing Customer Service User',
    'Billing Operations User', 'Care Plans Access', 'Case Classification AI Assistive Agent',
    'Context Service Admin', 'Context Service Runtime',
    'Create Billing Schedules From Billing Transactions API', 'CRM Analytics Plus Admin',
    'CRM User', 'Data Cloud Admin', 'Data Pipelines Add On User', 'Data Pipelines Base User',
    'Disease Surveillance', 'Disease Surveillance AI Assistive Agent', 'DocGen Designer',
    'DocGen Runtime User', 'DocGen User', 'Document AI', 'Document AI for Health',
    'Document Checklist', 'Dynamic Assessment Access', 'Einstein Case Classification User',
    'Einstein Sales Emails', 'EVV BRE Rules Access', 'EVV Care Visit Panel Access',
    'EVV Rules Engine Access', 'Field Service Admin Permissions',
    'Generate Invoices From Billing Schedule API', 'Generative AI Suggested Assessments',
    'Health Assistive Agent', 'HealthCare Analytics Admin',
    'Health Cloud Appointment Management', 'Health Cloud Foundation',
    'Health Cloud Member Services', 'Health Cloud Provider Network Management',
    'Health Cloud Provider Search Fields Access', 'Health Cloud Utilization Management',
    'Home Health Quote', 'ICM - Unmetered Usage', 'Industries Assessment',
    'Industries Licensing, Permitting, and Inspections (LPI) User', 'Industries Visit',
    'Manage Home Health', 'Manage Pricing and Billing', 'MCG Permission Set',
    'Omnistudio Admin', 'Omnistudio User', 'PlaceOrder API', 'Prompt Template Manager',
    'Prompt Template User', 'Rule Engine Designer', 'Rule Engine Runtime',
    'Salesforce Scheduler Resource', 'Suggested Assessment Responses'
};

Id me = UserInfo.getUserId();

// 1. Find the permission sets in this org
List<PermissionSet> found = [
    SELECT Id, Label, LicenseId FROM PermissionSet
    WHERE Label IN :labels AND IsOwnedByProfile = false
];
Set<String> foundLabels = new Set<String>();
for (PermissionSet ps : found) foundLabels.add(ps.Label);

// 2. Give you any permission set licences they need (IDs starting 0PL)
Set<Id> haveLicences = new Set<Id>();
for (PermissionSetLicenseAssign a : [SELECT PermissionSetLicenseId FROM PermissionSetLicenseAssign WHERE AssigneeId = :me]) {
    haveLicences.add(a.PermissionSetLicenseId);
}
Set<Id> neededLicences = new Set<Id>();
for (PermissionSet ps : found) {
    if (ps.LicenseId != null && String.valueOf(ps.LicenseId).startsWith('0PL') && !haveLicences.contains(ps.LicenseId)) {
        neededLicences.add(ps.LicenseId);
    }
}
List<PermissionSetLicenseAssign> newLicences = new List<PermissionSetLicenseAssign>();
for (Id licId : neededLicences) {
    newLicences.add(new PermissionSetLicenseAssign(AssigneeId = me, PermissionSetLicenseId = licId));
}
List<String> licenceErrors = new List<String>();
if (!newLicences.isEmpty()) {
    Database.SaveResult[] lr = Database.insert(newLicences, false);
    for (Integer i = 0; i < lr.size(); i++) {
        if (!lr[i].isSuccess()) licenceErrors.add(newLicences[i].PermissionSetLicenseId + ': ' + lr[i].getErrors()[0].getMessage());
    }
}

// 3. Assign the permission sets you don't have yet
Set<Id> already = new Set<Id>();
for (PermissionSetAssignment a : [SELECT PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId = :me]) {
    already.add(a.PermissionSetId);
}
List<PermissionSetAssignment> toAdd = new List<PermissionSetAssignment>();
List<String> toAddLabels = new List<String>();
List<String> skipped = new List<String>();
for (PermissionSet ps : found) {
    if (already.contains(ps.Id)) { skipped.add(ps.Label); continue; }
    toAdd.add(new PermissionSetAssignment(AssigneeId = me, PermissionSetId = ps.Id));
    toAddLabels.add(ps.Label);
}
List<String> assigned = new List<String>();
List<String> failed = new List<String>();
if (!toAdd.isEmpty()) {
    Database.SaveResult[] sr = Database.insert(toAdd, false);
    for (Integer i = 0; i < sr.size(); i++) {
        if (sr[i].isSuccess()) assigned.add(toAddLabels[i]);
        else failed.add(toAddLabels[i] + ' -> ' + sr[i].getErrors()[0].getMessage());
    }
}

// 4. Report
List<String> missing = new List<String>();
for (String l : labels) if (!foundLabels.contains(l)) missing.add(l);
missing.sort(); assigned.sort(); skipped.sort(); failed.sort();

System.debug(LoggingLevel.ERROR, '\n===== PERMISSION SET RESULT =====' +
    '\nLicences added: ' + (newLicences.size() - licenceErrors.size()) +
    (licenceErrors.isEmpty() ? '' : '\nLicence errors: ' + String.join(licenceErrors, '\n  ')) +
    '\n\nASSIGNED NOW (' + assigned.size() + '):\n  ' + String.join(assigned, '\n  ') +
    '\n\nALREADY HAD (' + skipped.size() + '):\n  ' + String.join(skipped, '\n  ') +
    '\n\nFAILED (' + failed.size() + '):\n  ' + String.join(failed, '\n  ') +
    '\n\nNOT IN THIS ORG (' + missing.size() + '):\n  ' + String.join(missing, '\n  ') +
    '\n=================================');
