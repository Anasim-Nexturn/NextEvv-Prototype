// HWCG demo data – family members for existing patients (HWCG step 1, #28).
// Safe to re-run: contacts are matched by name, relationships by patient + contact.
//
//   Mary Johnson  : Sarah Johnson (Daughter – Responsible Party, Emergency Contact)  [already exists]
//                   Michael Johnson (Son – Emergency Contact)
//   Shawna Green  : Emily Green (Daughter – Responsible Party, Power of Attorney)
//                   Robert Green (Spouse – Family Member)
//   Isabella Diaz : Carlos Diaz (Son – Responsible Party, Emergency Contact)
//                   Maria Lopez (Sibling – Emergency Contact)
//
// Run: sf apex run --file scripts/apex/hwcg-family-demo-data.apex --target-org hcorg

// patient name => list of 'First|Last|Relationship|Roles|Phone|Email'
Map<String, List<String>> families = new Map<String, List<String>>{
    'Mary Johnson'  => new List<String>{
        'Michael|Johnson|Son|Emergency Contact|(415) 555-0141|michael.johnson@example.com'
    },
    'Shawna Green'  => new List<String>{
        'Emily|Green|Daughter|Responsible Party;Power of Attorney|(415) 555-0152|emily.green@example.com',
        'Robert|Green|Spouse|Family Member|(415) 555-0153|robert.green@example.com'
    },
    'Isabella Diaz' => new List<String>{
        'Carlos|Diaz|Son|Responsible Party;Emergency Contact|(415) 555-0164|carlos.diaz@example.com',
        'Maria|Lopez|Sibling|Emergency Contact|(415) 555-0165|maria.lopez@example.com'
    }
};

Map<String, Id> patients = new Map<String, Id>();
for (Account a : [SELECT Id, Name FROM Account WHERE IsPersonAccount = true AND Name IN :families.keySet()]) {
    patients.put(a.Name, a.Id);
}

// Contacts (create if missing)
Map<String, Contact> contacts = new Map<String, Contact>();
Set<String> lastNames = new Set<String>();
for (List<String> rows : families.values()) {
    for (String row : rows) {
        lastNames.add(row.split('\\|')[1]);
    }
}
for (Contact c : [SELECT Id, FirstName, LastName FROM Contact WHERE LastName IN :lastNames AND AccountId = null]) {
    contacts.put(c.FirstName + ' ' + c.LastName, c);
}
List<Contact> newContacts = new List<Contact>();
for (List<String> rows : families.values()) {
    for (String row : rows) {
        List<String> p = row.split('\\|');
        String key = p[0] + ' ' + p[1];
        if (!contacts.containsKey(key)) {
            Contact c = new Contact(FirstName = p[0], LastName = p[1], Phone = p[4], Email = p[5]);
            contacts.put(key, c);
            newContacts.add(c);
        }
    }
}
insert newContacts;

// Relationships (create if missing)
Set<String> existing = new Set<String>();
for (Patient_Relationship__c r : [SELECT Patient__c, Contact__c FROM Patient_Relationship__c WHERE Patient__c IN :patients.values()]) {
    existing.add(r.Patient__c + '|' + r.Contact__c);
}
List<Patient_Relationship__c> rels = new List<Patient_Relationship__c>();
for (String patient : families.keySet()) {
    Id patientId = patients.get(patient);
    if (patientId == null) {
        System.debug('Patient not found: ' + patient);
        continue;
    }
    for (String row : families.get(patient)) {
        List<String> p = row.split('\\|');
        Contact c = contacts.get(p[0] + ' ' + p[1]);
        if (existing.contains(patientId + '|' + c.Id)) {
            continue;
        }
        rels.add(new Patient_Relationship__c(Patient__c = patientId, Contact__c = c.Id,
            Relationship__c = p[2], Roles__c = p[3], Active__c = true));
    }
}
insert rels;

System.debug('HWCG family demo data complete: ' + newContacts.size() + ' contacts, ' + rels.size() + ' relationships');
