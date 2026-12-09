# Demo – 10 Dec 2026 (Abuzar, Health Cloud)

Work done on 9 Dec 2026 in hcorg. About 15 minutes to show. Use the **Home Health** app.

## 1. Summary (say this first)

1. **Family members for a patient** (manager's task): checked the standard Health Cloud options, found the standard one is blocked in our org, and built a working solution with an "Add Family Member" button.
2. **HWCG franchise network**: corporate → 2 franchisees → 4 offices in Florida and Arizona, each with working hours and a service territory.
3. **Caregivers per office**: skills, certifications with expiry dates, availability and time off.

## 2. Family members (manager's task – HWCG step 1, #28)

### a) Standard options checked first

| Standard Health Cloud option | Status in hcorg |
|---|---|
| **Household** (Account Contact Relationship) – the recommended way | **Blocked.** "Allow users to relate a contact to multiple accounts" is on, but the org says Account Contact Relationship is "not supported" (even for admins). Re-saving and toggling the setting didn't help → needs a Salesforce Support case. |
| Contact-Contact Relationship / Reciprocal Roles | Not enabled in this org |
| Care Team | Available, but it is for care coordination, not a family list |

### b) What we built meanwhile (works today)

1. Open patient **Mary Johnson** → tab **Family Members**:
   - Sarah Johnson – Daughter – Responsible Party, Emergency Contact
   - Michael Johnson – Son – Emergency Contact
2. Click **Add Family Member** (top right). One form: first/last name, phone, email, relationship, roles. It creates the contact and links them to the patient in one step.
3. **Live demo:** open **Shawna Green** → Add Family Member → *David Green, Son, Emergency Contact* → Finish → he appears in Family Members (click refresh on the list if needed).
4. **Rule demo:** on **Mary Johnson**, Add Family Member with role **Responsible Party** → *"This patient already has an active Responsible Party (Sarah Johnson). Remove that role first."* Nothing is saved.
5. Open a family member (e.g. **Sarah Johnson**) → **Related** → **Patients** list shows which patient(s) she is related to.

Rules:
- The same person can't be linked to the same patient twice.
- Only one active Responsible Party per patient.
- Unchecking **Active** keeps the history instead of deleting.

Demo families: Mary Johnson, Shawna Green, Isabella Diaz (2 relatives each).

Talking point: *"Once Salesforce fixes Account Contact Relationship in our org, we can move this data into the standard Household model."*

## 3. Franchise and office hierarchy (HWCG Plan feature 1)

1. Accounts → open **HWCG Corporate** → ▼ menu → **View Account Hierarchy**:
   ```
   HWCG Corporate (Franchisor)
   ├─ Sunshine Home Care (Franchise, FL) → HWCG Miami Office, HWCG Tampa Office
   └─ Desert Care Partners (Franchise, AZ) → HWCG Phoenix Office, HWCG Tucson Office
   ```
2. Open **HWCG Phoenix Office**: Record Type = Office, Parent = Desert Care Partners, Operating Hours = Phoenix Office Hours.
3. Operating Hours → **Phoenix Office Hours**: Arizona time zone, Mon–Fri 8:00–18:00.
4. Service Territories → **Miami / Tampa / Phoenix / Tucson Territory**: active, office address, office hours.
5. Fix mentioned: **Florida Hours** had no time slots and India time zone → now New York time with Mon–Fri slots.

## 4. Caregivers per office (HWCG step 8 – #2, #150, #152, #154, #157, #339)

Open a caregiver (Care Resources) → new tabs **Skills | Service Territories | Absences** (added next to Home Visits).

| Office | Caregiver | Skills / certifications |
|---|---|---|
| Miami | Gracia Miller | Personal Care, Companion Care, Spanish, HHA (exp 30 Sep 2027) |
| Miami | Sarah Brown | Dementia Care, Wound Management, CNA (exp 30 Jun 2027) |
| Tampa | Kevin Smith | Personal Care, Medication Reminders, CNA (exp 31 Mar 2027) – **on vacation 21–23 Dec** |
| Phoenix | Asha Pranav | Companion Care, Dementia Care, HHA (exp 31 Dec 2027) |
| Phoenix | Robert Jackson | Personal Care, CNA – **expired 30 Nov 2026** |
| Tucson | Barbara Brooks | Companion Care, Medication Reminders, HHA – **expires 31 Dec 2026** |

Talking points:
- **Skill matching (#2, #150):** skills with levels let scheduling pick the right caregiver.
- **Certification expiry (#152, #339):** Robert Jackson's CNA has expired – show the End Date on his Skills tab.
- **Availability (#154):** each caregiver works the office hours in that territory.
- **Time off / substitute (#157):** Kevin Smith's visits on 21–23 Dec need a backup caregiver.

## 5. What was delivered (repo + org)

- Family members: Add Family Member flow + button, Family Members tab on the patient page, Patients list on the contact page, rules in Apex (`PatientRelationshipService`, 6 tests, 95% coverage).
- Account record type **Office**; 6 skills (Companion Care, Dementia Care, Medication Reminders, CNA Certification, HHA Certification, Spanish).
- Care Resource page with Skills / Service Territories / Absences tabs.
- Re-runnable scripts: `scripts/apex/hwcg-franchise-setup.apex`, `scripts/apex/hwcg-caregiver-setup.apex`, `scripts/apex/hwcg-family-demo-data.apex`.

## 6. Status against the plan

| Item | Status |
|---|---|
| Family members for a patient (manager's task) | Done with the custom solution; standard Household blocked by an org issue |
| Franchise / offices / territories / hours (Plan Day 4) | Done |
| Caregivers with skills, certifications, availability, time off (HWCG step 8) | Done for the demo (reused existing demo caregivers – no new licences) |
| Block scheduling when a certification is expired (#339) | Data ready; the scheduling check is next (with Shalu's booking checks) |
| Backup caregiver assignment (#157) | Next |
| Roles, sharing, permission sets (Plan Day 5) | Not started – owner to be agreed |

## 7. Open points / decisions needed

- **Salesforce Support case** for Account Contact Relationship (needed for the standard Household model) – OK to raise?
- **Family contacts visibility:** family contacts have no Account, so only their creator and admins see them. Decide before real users.
- **Licences:** only 4 Salesforce Platform + 1 Salesforce licence free, so caregivers reuse existing demo users.
- **Ownership:** Shalu is on HWCG steps 1–5; family members (step 1, #28) built by me – agree with Shalu. Confirm my list (steps 6–9, 11–15, 17–18), and who owns step 10 and roles/sharing.

## 8. Next

- Expired-certification check at scheduling (#339) and backup caregiver (#157).
- Then step 7 – care plan templates (goals, ADL tasks by time of day).
