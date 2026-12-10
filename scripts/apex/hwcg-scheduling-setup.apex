// HWCG step 8 – part 2 of 2: Caregiver & Scheduling demo (#2, #150, #157, #339). Phoenix only.
// Run part 1 (hwcg-scheduling-users.apex) first. Re-runnable: creates only what is missing.
// Uses only HWCG demo caregivers, so other developers' caregivers and territories are not touched.
//   - Visit type "HWCG Personal Care Visit" (1 hour) needs Personal Care + CNA Certification
//   - Maria Santos: valid CNA, preferred caregiver of Dorothy Hayes, vacation 21–23 Dec
//   - James Carter: valid CNA -> backup when Maria is away (#157)
//   - Linda Ortiz: CNA expired 30 Nov 2026 -> never offered (#339)
//   - Patient Dorothy Hayes (Phoenix) with unscheduled visits on 15 Dec and 22 Dec
// Run: sf apex run --file scripts/apex/hwcg-scheduling-setup.apex --target-org hcorg

Map<String, Id> skillIds = new Map<String, Id>();
for (Skill s : [SELECT Id, MasterLabel FROM Skill WHERE MasterLabel IN ('Personal Care', 'CNA Certification')]) {
    skillIds.put(s.MasterLabel, s.Id);
}
Id personalCare = skillIds.get('Personal Care');
Id cna = skillIds.get('CNA Certification');
ServiceTerritory phoenix = [SELECT Id, OperatingHoursId FROM ServiceTerritory WHERE Name = 'Phoenix Territory' LIMIT 1];

// 1. Visit type with required skills
WorkType wt;
List<WorkType> wts = [SELECT Id FROM WorkType WHERE Name = 'HWCG Personal Care Visit' LIMIT 1];
if (wts.isEmpty()) {
    wt = new WorkType(Name = 'HWCG Personal Care Visit', EstimatedDuration = 1, DurationType = 'Hours',
        Description = 'Home visit for bathing, dressing and daily living support. Needs a certified nursing assistant (CNA).');
    insert wt;
    insert new List<SkillRequirement>{
        new SkillRequirement(RelatedRecordId = wt.Id, SkillId = personalCare),
        new SkillRequirement(RelatedRecordId = wt.Id, SkillId = cna)
    };
} else {
    wt = wts[0];
}

// 2. Care resources for the demo users, with Phoenix as their primary territory
//    name -> CNA expiry (GMT)
Map<String, Datetime> cnaExpiry = new Map<String, Datetime>{
    'Maria Santos' => Datetime.newInstanceGmt(2027, 9, 30, 23, 59, 0),
    'James Carter' => Datetime.newInstanceGmt(2027, 5, 31, 23, 59, 0),
    'Linda Ortiz'  => Datetime.newInstanceGmt(2026, 11, 30, 23, 59, 0)   // expired
};
Map<String, ServiceResource> res = new Map<String, ServiceResource>();
for (ServiceResource r : [SELECT Id, Name FROM ServiceResource WHERE Name IN :cnaExpiry.keySet()]) {
    res.put(r.Name, r);
}
List<ServiceResource> newRes = new List<ServiceResource>();
for (User u : [SELECT Id, Name FROM User WHERE Username LIKE '%.hwcg.demo@example.com']) {
    if (!res.containsKey(u.Name)) {
        newRes.add(new ServiceResource(Name = u.Name, RelatedRecordId = u.Id, ResourceType = 'T', IsActive = true,
            Description = 'HWCG demo caregiver – Phoenix Office'));
    }
}
insert newRes;
for (ServiceResource r : newRes) {
    res.put(r.Name, r);
}

Set<Id> withTerritory = new Set<Id>();
for (ServiceTerritoryMember m : [SELECT ServiceResourceId FROM ServiceTerritoryMember WHERE ServiceResourceId IN :res.values()]) {
    withTerritory.add(m.ServiceResourceId);
}
Set<String> haveSkill = new Set<String>();
for (ServiceResourceSkill s : [SELECT ServiceResourceId, SkillId FROM ServiceResourceSkill WHERE ServiceResourceId IN :res.values()]) {
    haveSkill.add(s.ServiceResourceId + '|' + s.SkillId);
}
List<ServiceTerritoryMember> members = new List<ServiceTerritoryMember>();
List<ServiceResourceSkill> skills = new List<ServiceResourceSkill>();
Datetime skillStart = Datetime.newInstanceGmt(2025, 12, 1, 0, 0, 0);
for (String name : cnaExpiry.keySet()) {
    ServiceResource r = res.get(name);
    if (!withTerritory.contains(r.Id)) {
        members.add(new ServiceTerritoryMember(ServiceResourceId = r.Id, ServiceTerritoryId = phoenix.Id, TerritoryType = 'P',
            EffectiveStartDate = Datetime.newInstanceGmt(2026, 12, 1, 0, 0, 0), OperatingHoursId = phoenix.OperatingHoursId,
            Street = '3300 N Central Ave', City = 'Phoenix', StateCode = 'AZ', PostalCode = '85012', CountryCode = 'US',
            Latitude = 33.4895, Longitude = -112.0740));
    }
    if (!haveSkill.contains(r.Id + '|' + personalCare)) {
        skills.add(new ServiceResourceSkill(ServiceResourceId = r.Id, SkillId = personalCare, EffectiveStartDate = skillStart));
    }
    if (!haveSkill.contains(r.Id + '|' + cna)) {
        skills.add(new ServiceResourceSkill(ServiceResourceId = r.Id, SkillId = cna, EffectiveStartDate = skillStart,
            EffectiveEndDate = cnaExpiry.get(name)));
    }
}
insert members;
insert skills;

// 3. Maria Santos is on vacation 21–23 Dec (Phoenix time = UTC-7)
ServiceResource maria = res.get('Maria Santos');
if ([SELECT COUNT() FROM ResourceAbsence WHERE ResourceId = :maria.Id] == 0) {
    insert new ResourceAbsence(ResourceId = maria.Id, Type = 'Vacation',
        Start = Datetime.newInstanceGmt(2026, 12, 21, 7, 0, 0), End = Datetime.newInstanceGmt(2026, 12, 24, 6, 59, 0));
}

// 4. Demo patient Dorothy Hayes; preferred caregiver Maria Santos
Account dorothy;
List<Account> found = [SELECT Id FROM Account WHERE IsPersonAccount = true AND Name = 'Dorothy Hayes' LIMIT 1];
if (found.isEmpty()) {
    Id personRt = [SELECT Id FROM RecordType WHERE SobjectType = 'Account' AND IsPersonType = true LIMIT 1].Id;
    dorothy = new Account(RecordTypeId = personRt, FirstName = 'Dorothy', LastName = 'Hayes', PersonBirthdate = Date.newInstance(1941, 4, 12),
        Phone = '(602) 555-0147', BillingStreet = '2150 E Camelback Rd', BillingCity = 'Phoenix', BillingStateCode = 'AZ',
        BillingPostalCode = '85016', BillingCountryCode = 'US');
    insert dorothy;
} else {
    dorothy = found[0];
}
if ([SELECT COUNT() FROM ResourcePreference WHERE RelatedRecordId = :dorothy.Id AND ServiceResourceId = :maria.Id] == 0) {
    insert new ResourcePreference(RelatedRecordId = dorothy.Id, ServiceResourceId = maria.Id, PreferenceType = 'Preferred');
}

// 5. Unscheduled visits, window 8:00–18:00 Phoenix time. Work orders copy the skill requirements
//    from the visit type and the preferred caregiver from the patient.
Integer created = 0;
for (Integer day : new List<Integer>{ 15, 22 }) {
    String subject = 'Personal care visit – Dorothy Hayes (' + day + ' Dec)';
    if ([SELECT COUNT() FROM WorkOrder WHERE Subject = :subject] > 0) {
        continue;
    }
    WorkOrder wo = new WorkOrder(AccountId = dorothy.Id, WorkTypeId = wt.Id, ServiceTerritoryId = phoenix.Id, Subject = subject,
        Street = '2150 E Camelback Rd', City = 'Phoenix', StateCode = 'AZ', PostalCode = '85016', CountryCode = 'US',
        Latitude = 33.5092, Longitude = -112.0335, Duration = 1, DurationType = 'Hours');
    insert wo;
    insert new ServiceAppointment(ParentRecordId = wo.Id, Subject = subject, ServiceTerritoryId = phoenix.Id,
        EarliestStartTime = Datetime.newInstanceGmt(2026, 12, day, 15, 0, 0),
        DueDate = Datetime.newInstanceGmt(2026, 12, day + 1, 1, 0, 0),
        Duration = 1, DurationType = 'Hours',
        Street = wo.Street, City = wo.City, StateCode = wo.StateCode, PostalCode = wo.PostalCode, CountryCode = 'US',
        Latitude = wo.Latitude, Longitude = wo.Longitude);
    created++;
}

System.debug('HWCG|Care resources added: ' + newRes.size() + ', skills added: ' + skills.size() + ', visits added: ' + created);
