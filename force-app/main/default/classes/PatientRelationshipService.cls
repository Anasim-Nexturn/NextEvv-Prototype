/**
 * HWCG step 1 (#28 Family/contact relationships): rules for Patient_Relationship__c.
 *   - The same contact can be linked to a patient only once while the link is active.
 *     A different contact record with the same full name is treated as the same person.
 *   - A patient can have only one active Responsible Party.
 * Inactive relationships are ignored, so history can be kept by unchecking Active.
 */
public with sharing class PatientRelationshipService {

    public static final String RESPONSIBLE_PARTY = 'Responsible Party';

    public static void validate(List<Patient_Relationship__c> records) {
        Set<Id> patientIds = new Set<Id>();
        Set<Id> currentIds = new Set<Id>();
        for (Patient_Relationship__c rel : records) {
            if (rel.Active__c && rel.Patient__c != null) {
                patientIds.add(rel.Patient__c);
            }
            if (rel.Id != null) {
                currentIds.add(rel.Id);
            }
        }
        if (patientIds.isEmpty()) {
            return;
        }

        // Names of the contacts being linked now (a second contact record with the same name counts as the same person)
        Set<Id> contactIds = new Set<Id>();
        for (Patient_Relationship__c rel : records) {
            if (rel.Contact__c != null) {
                contactIds.add(rel.Contact__c);
            }
        }
        Map<Id, Contact> incomingContacts = new Map<Id, Contact>(
            [SELECT Id, Name FROM Contact WHERE Id IN :contactIds]
        );

        // Active links already saved for these patients (excluding the rows being saved now)
        Map<String, Patient_Relationship__c> savedLinks = new Map<String, Patient_Relationship__c>();
        Map<Id, Patient_Relationship__c> savedResponsible = new Map<Id, Patient_Relationship__c>();
        for (Patient_Relationship__c saved : [
            SELECT Id, Patient__c, Contact__c, Contact__r.Name, Roles__c
            FROM Patient_Relationship__c
            WHERE Patient__c IN :patientIds AND Active__c = true AND Id NOT IN :currentIds
        ]) {
            if (saved.Contact__c != null) {
                savedLinks.put(saved.Patient__c + '|' + saved.Contact__c, saved);
                savedLinks.put(saved.Patient__c + '|' + nameKey(saved.Contact__r.Name), saved);
            }
            if (hasRole(saved.Roles__c, RESPONSIBLE_PARTY)) {
                savedResponsible.put(saved.Patient__c, saved);
            }
        }

        // Also catch clashes inside the same save (for example a bulk load)
        Set<String> seenLinks = new Set<String>();
        Set<Id> seenResponsible = new Set<Id>();

        for (Patient_Relationship__c rel : records) {
            if (!rel.Active__c || rel.Patient__c == null) {
                continue;
            }
            if (rel.Contact__c != null) {
                String idKey = rel.Patient__c + '|' + rel.Contact__c;
                Contact incoming = incomingContacts.get(rel.Contact__c);
                String nameLinkKey = incoming == null ? null : rel.Patient__c + '|' + nameKey(incoming.Name);
                if (savedLinks.containsKey(idKey) || seenLinks.contains(idKey)) {
                    rel.Contact__c.addError('This contact is already linked to this patient');
                } else if (nameLinkKey != null && (savedLinks.containsKey(nameLinkKey) || seenLinks.contains(nameLinkKey))) {
                    rel.Contact__c.addError(incoming.Name + ' is already linked to this patient');
                }
                seenLinks.add(idKey);
                if (nameLinkKey != null) {
                    seenLinks.add(nameLinkKey);
                }
            }
            if (hasRole(rel.Roles__c, RESPONSIBLE_PARTY)) {
                Patient_Relationship__c existing = savedResponsible.get(rel.Patient__c);
                if (existing != null) {
                    String who = existing.Contact__r != null && existing.Contact__r.Name != null ? existing.Contact__r.Name : 'another contact';
                    rel.Roles__c.addError('This patient already has an active Responsible Party (' + who + '). Remove that role first');
                } else if (seenResponsible.contains(rel.Patient__c)) {
                    rel.Roles__c.addError('Only one active Responsible Party is allowed per patient');
                }
                seenResponsible.add(rel.Patient__c);
            }
        }
    }

    private static String nameKey(String fullName) {
        return 'name:' + (fullName == null ? '' : fullName.normalizeSpace().toLowerCase());
    }

    private static Boolean hasRole(String roles, String role) {
        if (String.isBlank(roles)) {
            return false;
        }
        return new Set<String>(roles.split(';')).contains(role);
    }
}
