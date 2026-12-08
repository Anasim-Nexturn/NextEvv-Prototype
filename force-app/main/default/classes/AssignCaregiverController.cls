/**
 * Behind the "Assign Caregiver" button on a Service Appointment (assignCaregiver LWC).
 * Lists the caregivers in the visit's territory with their hours this week and whether they are
 * available, busy (double booking / visit gap, REQ 5) or would go into overtime (REQ 11, warning only).
 * Assigning still goes through the normal AssignedResource triggers, so every booking rule applies.
 */
public with sharing class AssignCaregiverController {

    public class Candidate implements Comparable {
        @AuraEnabled public Id resourceId;
        @AuraEnabled public String name;
        @AuraEnabled public Decimal weekHours = 0;   // already booked this workweek (other visits)
        @AuraEnabled public Decimal hoursAfter = 0;  // if this visit is added
        @AuraEnabled public String status;           // available | overtime | busy | assigned
        @AuraEnabled public String note;
        @AuraEnabled public Boolean selectable = true;
        Decimal dayHours = 0;

        Integer rank() {
            return status == 'available' ? 0 : status == 'overtime' ? 1 : status == 'busy' ? 2 : 3;
        }

        public Integer compareTo(Object other) {
            Candidate o = (Candidate) other;
            if (rank() != o.rank()) {
                return rank() < o.rank() ? -1 : 1;
            }
            if (weekHours != o.weekHours) {
                return weekHours < o.weekHours ? -1 : 1; // least-loaded first
            }
            return name.compareTo(o.name);
        }
    }

    public class Context {
        @AuraEnabled public Id appointmentId;
        @AuraEnabled public String appointmentNumber;
        @AuraEnabled public String whenLabel;
        @AuraEnabled public Decimal visitHours;
        @AuraEnabled public String territoryName;
        @AuraEnabled public Decimal weeklyLimit;
        @AuraEnabled public Integer gapMinutes;
        @AuraEnabled public String problem;          // why caregivers can't be listed, if any
        @AuraEnabled public List<Candidate> candidates = new List<Candidate>();
    }

    private static final Set<String> INACTIVE_CATEGORIES = new Set<String>{ 'Canceled', 'CannotComplete' };

    @AuraEnabled
    public static Context getContext(Id appointmentId) {
        ServiceAppointment sa = [
            SELECT Id, AppointmentNumber, SchedStartTime, SchedEndTime, ServiceTerritoryId, ServiceTerritory.Name
            FROM ServiceAppointment WHERE Id = :appointmentId
        ];
        Context ctx = new Context();
        ctx.appointmentId = sa.Id;
        ctx.appointmentNumber = sa.AppointmentNumber;
        ctx.territoryName = sa.ServiceTerritory == null ? null : sa.ServiceTerritory.Name;
        ctx.gapMinutes = BookingValidationService.visitGapMinutes();
        OT_Rule__mdt rule = OT_Rule__mdt.getInstance('Default');
        ctx.weeklyLimit = (rule != null && rule.Weekly_Threshold_Hours__c != null) ? rule.Weekly_Threshold_Hours__c : 40;
        Decimal dailyLimit = rule == null ? null : rule.Daily_Threshold_Hours__c;

        Datetime s = sa.SchedStartTime;
        Datetime e = sa.SchedEndTime;
        if (s == null || e == null) {
            ctx.problem = 'Set the Scheduled Start and Scheduled End on this visit first, so caregivers can be checked for that time.';
            return ctx;
        }
        if (sa.ServiceTerritoryId == null) {
            ctx.problem = 'Set the territory (Care Resource Service Region) on this visit first; caregivers are listed from that territory.';
            return ctx;
        }
        ctx.visitHours = BookingValidationService.hoursOf(s, e, null, null);
        ctx.whenLabel = s.format('EEE d MMM yyyy, h:mm a') + ' – ' + e.format('h:mm a');

        Date monday = BookingValidationService.weekStartOf(s.date());
        Datetime weekStart = Datetime.newInstance(monday, Time.newInstance(0, 0, 0, 0));
        Datetime weekEnd = Datetime.newInstance(monday.addDays(7), Time.newInstance(0, 0, 0, 0));

        // Caregivers who are members of the visit's territory at the time of the visit
        Map<Id, Candidate> byId = new Map<Id, Candidate>();
        for (ServiceTerritoryMember m : [
            SELECT ServiceResourceId, ServiceResource.Name
            FROM ServiceTerritoryMember
            WHERE ServiceTerritoryId = :sa.ServiceTerritoryId
              AND ServiceResource.IsActive = true
              AND EffectiveStartDate <= :s
              AND (EffectiveEndDate = null OR EffectiveEndDate >= :e)
            ORDER BY ServiceResource.Name
            LIMIT 500
        ]) {
            if (!byId.containsKey(m.ServiceResourceId)) {
                Candidate c = new Candidate();
                c.resourceId = m.ServiceResourceId;
                c.name = m.ServiceResource.Name;
                byId.put(c.resourceId, c);
            }
        }
        if (byId.isEmpty()) {
            ctx.problem = 'No active caregivers are members of ' + ctx.territoryName + ' at the time of this visit.';
            return ctx;
        }

        Set<Id> alreadyAssigned = new Set<Id>();
        for (AssignedResource ar : [SELECT ServiceResourceId FROM AssignedResource WHERE ServiceAppointmentId = :sa.Id]) {
            alreadyAssigned.add(ar.ServiceResourceId);
        }

        // Their other active visits this week, plus anything close enough to clash with the visit gap
        Datetime rangeStart = s.addMinutes(-ctx.gapMinutes) < weekStart ? s.addMinutes(-ctx.gapMinutes) : weekStart;
        Datetime rangeEnd = e.addMinutes(ctx.gapMinutes) > weekEnd ? e.addMinutes(ctx.gapMinutes) : weekEnd;
        for (AssignedResource ar : [
            SELECT ServiceResourceId, ServiceAppointment.AppointmentNumber,
                   ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime
            FROM AssignedResource
            WHERE ServiceResourceId IN :byId.keySet()
              AND ServiceAppointmentId != :sa.Id
              AND ServiceAppointment.StatusCategory NOT IN :INACTIVE_CATEGORIES
              AND ServiceAppointment.SchedStartTime < :rangeEnd
              AND ServiceAppointment.SchedEndTime > :rangeStart
        ]) {
            Candidate c = byId.get(ar.ServiceResourceId);
            Datetime os = ar.ServiceAppointment.SchedStartTime;
            Datetime oe = ar.ServiceAppointment.SchedEndTime;
            if (os >= weekStart && os < weekEnd) {
                Decimal h = BookingValidationService.hoursOf(os, oe, null, null);
                c.weekHours += h;
                if (os.date() == s.date()) {
                    c.dayHours += h;
                }
            }
            if (c.status != 'busy' && BookingValidationService.overlapsWithGap(s, e, os, oe, ctx.gapMinutes)) {
                c.status = 'busy';
                c.note = 'Not available: ' + BookingValidationService.describeClash(
                    ar.ServiceAppointment.AppointmentNumber, s, e, os, oe, ctx.gapMinutes);
            }
        }

        for (Candidate c : byId.values()) {
            c.weekHours = c.weekHours.setScale(1);
            c.hoursAfter = (c.weekHours + ctx.visitHours).setScale(1);
            if (alreadyAssigned.contains(c.resourceId)) {
                c.status = 'assigned';
                c.note = 'Already assigned to this visit.';
                c.selectable = false;
            } else if (c.status == 'busy') {
                c.selectable = false;
            } else if (c.hoursAfter > ctx.weeklyLimit) {
                c.status = 'overtime';
                c.note = 'Weekly limit reached: ' + c.name + ' already has ' + c.weekHours + ' hrs this week. This '
                    + ctx.visitHours.setScale(1) + '-hr visit makes ' + c.hoursAfter + ' hrs, '
                    + (c.hoursAfter - ctx.weeklyLimit).setScale(1) + ' hrs over the ' + ctx.weeklyLimit.setScale(0) + '-hr limit.';
            } else if (dailyLimit != null && c.dayHours + ctx.visitHours > dailyLimit) {
                c.status = 'overtime';
                c.note = 'Daily limit reached: ' + c.name + ' would have ' + (c.dayHours + ctx.visitHours).setScale(1)
                    + ' hrs that day, over the ' + dailyLimit.setScale(0) + '-hr daily limit.';
            } else {
                c.status = 'available';
                c.note = (ctx.weeklyLimit - c.hoursAfter).setScale(1) + ' hrs left before the weekly limit after this visit.';
            }
            ctx.candidates.add(c);
        }
        ctx.candidates.sort();
        return ctx;
    }

    /**
     * Assigns the caregiver. If the booking would take them into overtime, overtimeConfirmed must be true
     * (the user clicked "Assign anyway"); otherwise nothing is saved and the warning is returned.
     */
    @AuraEnabled
    public static String assign(Id appointmentId, Id resourceId, Boolean overtimeConfirmed) {
        Context ctx = getContext(appointmentId);
        Candidate chosen;
        for (Candidate c : ctx.candidates) {
            if (c.resourceId == resourceId) {
                chosen = c;
            }
        }
        if (chosen != null && chosen.status == 'overtime' && overtimeConfirmed != true) {
            throw error(chosen.note + ' Confirm to assign anyway.');
        }
        // The user has seen the warning (or there is no overtime), so the overtime limit check can let it through
        BookingValidationService.overtimeConfirmed = true;
        try {
            insert new AssignedResource(ServiceAppointmentId = appointmentId, ServiceResourceId = resourceId);
        } catch (DmlException ex) {
            throw error(ex.getDmlMessage(0));
        } finally {
            BookingValidationService.overtimeConfirmed = false;
        }
        return chosen != null && chosen.status == 'overtime' ? 'overtime' : 'ok';
    }

    private static AuraHandledException error(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}