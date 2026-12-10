// HWCG prototype – franchise and office foundation (Plan Day 4).
// Safe to re-run: every record is looked up by name and only created or updated when needed.
//
// Creates:
//   HWCG Corporate (Franchisor)
//     ├─ Sunshine Home Care (Franchise, FL) ── Miami Office, Tampa Office   (Office)
//     └─ Desert Care Partners (Franchise, AZ) ── Phoenix Office, Tucson Office (Office)
//   Operating Hours with Mon–Fri 08:00–18:00 Time Slots for each office
//   One Service Territory per office (Miami territory is reused)
//   Fixes "Florida Hours" (no time slots, wrong time zone)
//
// Run: sf apex run --file scripts/apex/hwcg-franchise-setup.apex --target-org hcorg

Map<String, Id> rt = new Map<String, Id>();
for (RecordType r : [SELECT Id, DeveloperName FROM RecordType WHERE SobjectType = 'Account' AND DeveloperName IN ('Franchisor', 'Franchise', 'Office')]) {
    rt.put(r.DeveloperName, r.Id);
}

// ---------- Accounts ----------
Map<String, Account> accts = new Map<String, Account>();
for (Account a : [SELECT Id, Name FROM Account WHERE Name IN ('HWCG Corporate', 'Sunshine Home Care', 'Desert Care Partners', 'HWCG Miami Office', 'HWCG Tampa Office', 'HWCG Phoenix Office', 'HWCG Tucson Office')]) {
    accts.put(a.Name, a);
}

Account upsertAccount(Map<String, Account> existing, String name, Id recordTypeId, Id parentId, String street, String city, String state, String postal, String phone) {
    Account a = existing.containsKey(name) ? existing.get(name) : new Account(Name = name);
    a.RecordTypeId = recordTypeId;
    a.ParentId = parentId;
    a.BillingStreet = street;
    a.BillingCity = city;
    a.BillingStateCode = state;
    a.BillingPostalCode = postal;
    a.BillingCountryCode = 'US';
    a.Phone = phone;
    upsert a;
    existing.put(name, a);
    return a;
}

Account corp     = upsertAccount(accts, 'HWCG Corporate',       rt.get('Franchisor'), null,    '100 Corporate Way',   'Omaha',   'NE', '68102', '(402) 555-0100');
Account flFran   = upsertAccount(accts, 'Sunshine Home Care',   rt.get('Franchise'),  corp.Id, '200 Sunshine Blvd',   'Orlando', 'FL', '32801', '(407) 555-0200');
Account azFran   = upsertAccount(accts, 'Desert Care Partners', rt.get('Franchise'),  corp.Id, '300 Desert Rd',       'Phoenix', 'AZ', '85004', '(602) 555-0300');

// ---------- Operating Hours + Time Slots ----------
List<String> weekdays = new List<String>{ 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday' };

OperatingHours upsertHours(String name, String tz) {
    List<OperatingHours> found = [SELECT Id, TimeZone FROM OperatingHours WHERE Name = :name LIMIT 1];
    OperatingHours oh = found.isEmpty() ? new OperatingHours(Name = name) : found[0];
    oh.TimeZone = tz;
    upsert oh;
    Set<String> haveDays = new Set<String>();
    for (TimeSlot ts : [SELECT DayOfWeek FROM TimeSlot WHERE OperatingHoursId = :oh.Id]) {
        haveDays.add(ts.DayOfWeek);
    }
    List<TimeSlot> slots = new List<TimeSlot>();
    for (String d : new List<String>{ 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday' }) {
        if (!haveDays.contains(d)) {
            slots.add(new TimeSlot(OperatingHoursId = oh.Id, DayOfWeek = d, Type = 'Normal',
                                   StartTime = Time.newInstance(8, 0, 0, 0), EndTime = Time.newInstance(18, 0, 0, 0)));
        }
    }
    insert slots;
    return oh;
}

OperatingHours miamiHrs   = upsertHours('Miami Office Hours',   'America/New_York');
OperatingHours tampaHrs   = upsertHours('Tampa Office Hours',   'America/New_York');
OperatingHours phoenixHrs = upsertHours('Phoenix Office Hours', 'America/Phoenix');
OperatingHours tucsonHrs  = upsertHours('Tucson Office Hours',  'America/Phoenix');
upsertHours('Florida Hours', 'America/New_York'); // fix: had no time slots and Asia/Kolkata time zone

// ---------- Offices ----------
Account miami   = upsertAccount(accts, 'HWCG Miami Office',   rt.get('Office'), flFran.Id, '400 Biscayne Blvd',   'Miami',   'FL', '33132', '(305) 555-0400');
Account tampa   = upsertAccount(accts, 'HWCG Tampa Office',   rt.get('Office'), flFran.Id, '500 Bayshore Blvd',   'Tampa',   'FL', '33606', '(813) 555-0500');
Account phoenix = upsertAccount(accts, 'HWCG Phoenix Office', rt.get('Office'), azFran.Id, '600 Camelback Rd',    'Phoenix', 'AZ', '85013', '(602) 555-0600');
Account tucson  = upsertAccount(accts, 'HWCG Tucson Office',  rt.get('Office'), azFran.Id, '700 Speedway Blvd',   'Tucson',  'AZ', '85719', '(520) 555-0700');

miami.OperatingHoursId   = miamiHrs.Id;
tampa.OperatingHoursId   = tampaHrs.Id;
phoenix.OperatingHoursId = phoenixHrs.Id;
tucson.OperatingHoursId  = tucsonHrs.Id;
update new List<Account>{ miami, tampa, phoenix, tucson };

// ---------- Service Territories ----------
void upsertTerritory(String name, String altName, Id hoursId, Account office) {
    List<ServiceTerritory> found = [SELECT Id FROM ServiceTerritory WHERE Name IN (:name, :altName) LIMIT 1];
    ServiceTerritory st = found.isEmpty() ? new ServiceTerritory() : found[0];
    st.Name = name;
    st.OperatingHoursId = hoursId;
    st.IsActive = true;
    st.Street = office.BillingStreet;
    st.City = office.BillingCity;
    st.StateCode = office.BillingStateCode;
    st.PostalCode = office.BillingPostalCode;
    st.CountryCode = 'US';
    st.Description = 'Service territory for ' + office.Name;
    st.Office__c = office.Id;   // shows the office's caregivers on the office page
    upsert st;
}

upsertTerritory('Miami Territory',   'Miami', miamiHrs.Id,   miami);   // reuses the existing "Miami" territory
upsertTerritory('Tampa Territory',   null,    tampaHrs.Id,   tampa);
upsertTerritory('Phoenix Territory', null,    phoenixHrs.Id, phoenix);
upsertTerritory('Tucson Territory',  null,    tucsonHrs.Id,  tucson);

System.debug('HWCG franchise setup complete');
