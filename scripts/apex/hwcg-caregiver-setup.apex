// HWCG prototype – caregiver setup for the FL / AZ offices (HWCG step 8).
// Run AFTER scripts/apex/hwcg-franchise-setup.apex. Safe to re-run.
//
// Reuses the existing Home Health demo caregivers (no new users / licences):
//   Miami   : Gracia Miller, Sarah Brown
//   Tampa   : Kevin Smith
//   Phoenix : Asha Pranav, Robert Jackson
//   Tucson  : Barbara Brooks
// For each caregiver it adds:
//   - secondary territory membership in the office territory, with the office's working hours
//   - home-care skills; certifications (CNA / HHA) carry an expiry date in EffectiveEndDate
// Demo scenarios:
//   - Robert Jackson's CNA certification EXPIRED on 30 Nov 2026
//   - Barbara Brooks's HHA certification expires on 31 Dec 2026 (expiring soon)
//   - Kevin Smith is on vacation 21–23 Dec 2026 (needs a substitute caregiver)
//
// Run: sf apex run --file scripts/apex/hwcg-caregiver-setup.apex --target-org hcorg

Map<String, Id> skillIds = new Map<String, Id>();
for (Skill s : [SELECT Id, DeveloperName FROM Skill]) {
    skillIds.put(s.DeveloperName, s.Id);
}

Map<String, ServiceResource> resources = new Map<String, ServiceResource>();
for (ServiceResource r : [SELECT Id, Name FROM ServiceResource WHERE Name IN ('Gracia Miller', 'Sarah Brown', 'Kevin Smith', 'Asha Pranav', 'Robert Jackson', 'Barbara Brooks')]) {
    resources.put(r.Name, r);
}

Map<String, ServiceTerritory> territories = new Map<String, ServiceTerritory>();
for (ServiceTerritory t : [SELECT Id, Name, OperatingHoursId FROM ServiceTerritory WHERE Name IN ('Miami Territory', 'Tampa Territory', 'Phoenix Territory', 'Tucson Territory')]) {
    territories.put(t.Name, t);
}

Datetime startOfSetup = Datetime.newInstance(2026, 12, 1, 0, 0, 0);

// ---------- Territory membership ----------
Map<String, String> caregiverOffice = new Map<String, String>{
    'Gracia Miller'  => 'Miami Territory',
    'Sarah Brown'    => 'Miami Territory',
    'Kevin Smith'    => 'Tampa Territory',
    'Asha Pranav'    => 'Phoenix Territory',
    'Robert Jackson' => 'Phoenix Territory',
    'Barbara Brooks' => 'Tucson Territory'
};

Set<String> existingMembership = new Set<String>();
for (ServiceTerritoryMember m : [SELECT ServiceResourceId, ServiceTerritoryId FROM ServiceTerritoryMember WHERE ServiceTerritory.Name IN :caregiverOffice.values()]) {
    existingMembership.add(m.ServiceResourceId + '|' + m.ServiceTerritoryId);
}

List<ServiceTerritoryMember> newMembers = new List<ServiceTerritoryMember>();
for (String name : caregiverOffice.keySet()) {
    ServiceResource r = resources.get(name);
    ServiceTerritory t = territories.get(caregiverOffice.get(name));
    if (r == null || t == null || existingMembership.contains(r.Id + '|' + t.Id)) {
        continue;
    }
    newMembers.add(new ServiceTerritoryMember(
        ServiceResourceId  = r.Id,
        ServiceTerritoryId = t.Id,
        TerritoryType      = 'S',
        EffectiveStartDate = startOfSetup,
        OperatingHoursId   = t.OperatingHoursId
    ));
}
insert newMembers;

// ---------- Skills and certifications ----------
// caregiver => list of 'SkillDeveloperName:level:expiry(yyyy-mm-dd or blank)'
Map<String, List<String>> caregiverSkills = new Map<String, List<String>>{
    'Gracia Miller'  => new List<String>{ 'Personal_Care:8:', 'Companion_Care:7:', 'Spanish:9:', 'HHA_Certification:1:2027-09-30' },
    'Sarah Brown'    => new List<String>{ 'Dementia_Care:8:', 'Wound_Management:7:', 'CNA_Certification:1:2027-06-30' },
    'Kevin Smith'    => new List<String>{ 'Personal_Care:9:', 'Medication_Reminders:8:', 'CNA_Certification:1:2027-03-31' },
    'Asha Pranav'    => new List<String>{ 'Companion_Care:8:', 'Dementia_Care:6:', 'HHA_Certification:1:2027-12-31' },
    'Robert Jackson' => new List<String>{ 'Personal_Care:7:', 'CNA_Certification:1:2026-11-30' },
    'Barbara Brooks' => new List<String>{ 'Companion_Care:7:', 'Medication_Reminders:6:', 'HHA_Certification:1:2026-12-31' }
};

Map<String, ServiceResourceSkill> existingSkills = new Map<String, ServiceResourceSkill>();
for (ServiceResourceSkill s : [SELECT Id, ServiceResourceId, SkillId FROM ServiceResourceSkill WHERE ServiceResource.Name IN :caregiverSkills.keySet()]) {
    existingSkills.put(s.ServiceResourceId + '|' + s.SkillId, s);
}

List<ServiceResourceSkill> skillRows = new List<ServiceResourceSkill>();
for (String name : caregiverSkills.keySet()) {
    ServiceResource r = resources.get(name);
    if (r == null) {
        continue;
    }
    for (String spec : caregiverSkills.get(name)) {
        List<String> parts = spec.split(':', -1);
        Id skillId = skillIds.get(parts[0]);
        if (skillId == null) {
            System.debug('Skill not found: ' + parts[0]);
            continue;
        }
        ServiceResourceSkill row = existingSkills.containsKey(r.Id + '|' + skillId)
            ? existingSkills.get(r.Id + '|' + skillId)
            : new ServiceResourceSkill(ServiceResourceId = r.Id, SkillId = skillId);
        row.SkillLevel = Decimal.valueOf(parts[1]);
        if (row.Id == null) {
            row.EffectiveStartDate = Datetime.newInstance(2025, 12, 1, 0, 0, 0);
        }
        if (String.isNotBlank(parts[2])) {
            Date d = Date.valueOf(parts[2]);
            row.EffectiveEndDate = Datetime.newInstance(d.year(), d.month(), d.day(), 23, 59, 0);
        }
        skillRows.add(row);
    }
}
upsert skillRows;

// ---------- Time off ----------
ServiceResource kevin = resources.get('Kevin Smith');
Datetime absStart = Datetime.newInstance(2026, 12, 21, 0, 0, 0);
if (kevin != null && [SELECT COUNT() FROM ResourceAbsence WHERE ResourceId = :kevin.Id AND Start = :absStart] == 0) {
    insert new ResourceAbsence(
        ResourceId   = kevin.Id,
        Type         = 'Vacation',
        Start        = absStart,
        End          = Datetime.newInstance(2026, 12, 23, 23, 59, 0),
        Description  = 'HWCG demo: caregiver on leave – visits need a substitute'
    );
}

System.debug('HWCG caregiver setup complete: ' + newMembers.size() + ' territory memberships, ' + skillRows.size() + ' skills');
