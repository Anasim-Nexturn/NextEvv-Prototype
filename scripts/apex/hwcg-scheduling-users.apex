// HWCG step 8 – part 1 of 2: demo caregiver users for the scheduling demo (Phoenix only).
// These caregivers are used ONLY by the HWCG demo, so other developers' data is not affected.
// Uses 3 Salesforce Platform licences and 3 Field Service Scheduling licences.
// Re-runnable. Run part 2 (hwcg-scheduling-setup.apex) afterwards – users and data can't be saved in one run.
// Run: sf apex run --file scripts/apex/hwcg-scheduling-users.apex --target-org hcorg

Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard Platform User' LIMIT 1];
List<List<String>> people = new List<List<String>>{
    new List<String>{ 'Maria', 'Santos', 'msantos' },
    new List<String>{ 'James', 'Carter', 'jcarter' },
    new List<String>{ 'Linda', 'Ortiz', 'lortiz' }
};

Map<String, User> existing = new Map<String, User>();
for (User u : [SELECT Id, Username FROM User WHERE Username LIKE '%.hwcg.demo@example.com']) {
    existing.put(u.Username, u);
}
List<User> toInsert = new List<User>();
for (List<String> person : people) {
    String username = person[2] + '.hwcg.demo@example.com';
    if (existing.containsKey(username)) {
        continue;
    }
    toInsert.add(new User(FirstName = person[0], LastName = person[1], Alias = person[2],
        Username = username, Email = person[2] + '.hwcg.demo@example.com', ProfileId = p.Id,
        TimeZoneSidKey = 'America/Phoenix', LocaleSidKey = 'en_US', LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8',
        Title = 'Caregiver – HWCG Phoenix Office (demo)'));
}
insert toInsert;

// Field Service licence + permissions so the scheduler can offer them
List<User> demoUsers = [SELECT Id FROM User WHERE Username LIKE '%.hwcg.demo@example.com'];
Map<String, Id> ps = new Map<String, Id>();
for (PermissionSet s : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('FSL_Resource_License', 'FSL_Resource_Permissions')]) {
    ps.put(s.Name, s.Id);
}
Set<String> have = new Set<String>();
for (PermissionSetAssignment a : [SELECT AssigneeId, PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId IN :demoUsers]) {
    have.add(a.AssigneeId + '|' + a.PermissionSetId);
}
List<PermissionSetAssignment> licences = new List<PermissionSetAssignment>();
List<PermissionSetAssignment> perms = new List<PermissionSetAssignment>();
for (User u : demoUsers) {
    if (!have.contains(u.Id + '|' + ps.get('FSL_Resource_License'))) {
        licences.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.get('FSL_Resource_License')));
    }
    if (!have.contains(u.Id + '|' + ps.get('FSL_Resource_Permissions'))) {
        perms.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.get('FSL_Resource_Permissions')));
    }
}
insert licences; // the licence must exist before the permission set that needs it
insert perms;
System.debug('HWCG|Users added: ' + toInsert.size() + ', permission sets assigned: ' + (licences.size() + perms.size()));
