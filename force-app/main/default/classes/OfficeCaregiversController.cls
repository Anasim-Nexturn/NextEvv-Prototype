/**
 * HWCG office page: lists the caregivers who work in the office's service territories
 * (ServiceTerritory.Office__c = office), with membership type, certifications and current leave.
 */
public with sharing class OfficeCaregiversController {

    public class Caregiver {
        @AuraEnabled public Id resourceId;
        @AuraEnabled public String name;
        @AuraEnabled public String territory;
        @AuraEnabled public String membership;
        @AuraEnabled public String certifications;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean hasExpired;
    }

    private static final Set<String> CERTIFICATIONS = new Set<String>{ 'CNA Certification', 'HHA Certification' };

    @AuraEnabled(cacheable=true)
    public static List<Caregiver> getCaregivers(Id officeId) {
        Datetime now = System.now();
        List<ServiceTerritoryMember> members = [
            SELECT ServiceResourceId, ServiceResource.Name, ServiceTerritory.Name, ServiceTerritory.OperatingHours.TimeZone, TerritoryType
            FROM ServiceTerritoryMember
            WHERE ServiceTerritory.Office__c = :officeId
              AND ServiceResource.IsActive = true
              AND EffectiveStartDate <= :now
              AND (EffectiveEndDate = null OR EffectiveEndDate > :now)
            ORDER BY ServiceResource.Name
        ];
        // Show dates in the office time zone, not the viewer's
        String tz = UserInfo.getTimeZone().getID();
        if (!members.isEmpty() && members[0].ServiceTerritory.OperatingHours != null && members[0].ServiceTerritory.OperatingHours.TimeZone != null) {
            tz = members[0].ServiceTerritory.OperatingHours.TimeZone;
        }
        Set<Id> resourceIds = new Set<Id>();
        for (ServiceTerritoryMember m : members) {
            resourceIds.add(m.ServiceResourceId);
        }

        Map<Id, List<String>> certsByResource = new Map<Id, List<String>>();
        Map<Id, Boolean> expiredByResource = new Map<Id, Boolean>();
        for (ServiceResourceSkill s : [
            SELECT ServiceResourceId, Skill.MasterLabel, EffectiveEndDate
            FROM ServiceResourceSkill
            WHERE ServiceResourceId IN :resourceIds AND Skill.MasterLabel IN :CERTIFICATIONS
            ORDER BY Skill.MasterLabel
        ]) {
            String label = s.Skill.MasterLabel.removeEnd(' Certification');
            if (s.EffectiveEndDate == null) {
                label += ' (no expiry)';
            } else if (s.EffectiveEndDate < now) {
                label += ' – EXPIRED ' + s.EffectiveEndDate.format('d MMM yyyy', tz);
                expiredByResource.put(s.ServiceResourceId, true);
            } else {
                label += ' – valid to ' + s.EffectiveEndDate.format('d MMM yyyy', tz);
            }
            if (!certsByResource.containsKey(s.ServiceResourceId)) {
                certsByResource.put(s.ServiceResourceId, new List<String>());
            }
            certsByResource.get(s.ServiceResourceId).add(label);
        }

        // Leave that is current or starts in the next 30 days
        Map<Id, String> leaveByResource = new Map<Id, String>();
        for (ResourceAbsence a : [
            SELECT ResourceId, Type, Start, End
            FROM ResourceAbsence
            WHERE ResourceId IN :resourceIds AND End > :now AND Start < :now.addDays(30)
            ORDER BY Start
        ]) {
            if (!leaveByResource.containsKey(a.ResourceId)) {
                String what = String.isBlank(a.Type) ? 'Absence' : a.Type;
                leaveByResource.put(a.ResourceId, a.Start <= now
                    ? 'On ' + what.toLowerCase() + ' until ' + a.End.format('d MMM', tz)
                    : what + ' ' + a.Start.format('d MMM', tz) + ' – ' + a.End.format('d MMM', tz));
            }
        }

        List<Caregiver> result = new List<Caregiver>();
        for (ServiceTerritoryMember m : members) {
            Caregiver c = new Caregiver();
            c.resourceId = m.ServiceResourceId;
            c.name = m.ServiceResource.Name;
            c.territory = m.ServiceTerritory.Name;
            c.membership = m.TerritoryType == 'P' ? 'Primary' : (m.TerritoryType == 'S' ? 'Secondary' : 'Relocation');
            c.certifications = certsByResource.containsKey(m.ServiceResourceId)
                ? String.join(certsByResource.get(m.ServiceResourceId), '; ') : 'None';
            c.hasExpired = expiredByResource.containsKey(m.ServiceResourceId);
            c.status = leaveByResource.containsKey(m.ServiceResourceId) ? leaveByResource.get(m.ServiceResourceId) : 'Available';
            result.add(c);
        }
        return result;
    }
}
