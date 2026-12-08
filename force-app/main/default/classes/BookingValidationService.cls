/**
 * Step 3 "BOOK" of the HWCG care journey: checks run every time a visit is booked or moved.
 *   REQ 5  - block double-booking of a caregiver, including a minimum gap between visits
 *            (check-out and travel time, Booking Setting "Default" > Visit Gap Minutes, default 30)
 *   REQ 10 - hard stop when the client's authorized units would be exceeded (permissioned override)
 *   REQ 11 - warn (not block) when a booking takes a caregiver over the weekly/daily overtime limit
 */
public with sharing class BookingValidationService {

    public static final String OVERRIDE_PERMISSION = 'Override_Authorization_Check';
    private static final Set<String> INACTIVE_CATEGORIES = new Set<String>{ 'Canceled', 'CannotComplete' };
    private static final Set<String> INACTIVE_STATUSES = new Set<String>{ 'Canceled', 'Cannot Complete' };

    // ------------------------------------------------------------------
    // REQ 10: authorization hard stop (ServiceAppointment, before insert/update)
    // ------------------------------------------------------------------
    public static void validateAuthorizations(List<ServiceAppointment> appts, Map<Id, ServiceAppointment> oldMap) {
        Map<Id, List<ServiceAppointment>> byItem = new Map<Id, List<ServiceAppointment>>();
        Set<Id> checkedIds = new Set<Id>();

        for (ServiceAppointment sa : appts) {
            if (sa.Units_Required__c == null) {
                sa.Units_Required__c = hoursOf(sa.SchedStartTime, sa.SchedEndTime, sa.Duration, sa.DurationType);
            }
            if (sa.Care_Preauth_Item__c == null || isInactive(sa)) {
                continue;
            }
            ServiceAppointment old = oldMap == null ? null : oldMap.get(sa.Id);
            Boolean changed = old == null
                || old.Care_Preauth_Item__c != sa.Care_Preauth_Item__c
                || old.Units_Required__c != sa.Units_Required__c
                || isInactive(old);
            if (!changed) {
                continue;
            }
            if (!byItem.containsKey(sa.Care_Preauth_Item__c)) {
                byItem.put(sa.Care_Preauth_Item__c, new List<ServiceAppointment>());
            }
            byItem.get(sa.Care_Preauth_Item__c).add(sa);
            if (sa.Id != null) {
                checkedIds.add(sa.Id);
            }
        }
        if (byItem.isEmpty()) {
            return;
        }

        Map<Id, CarePreauthItem> items = new Map<Id, CarePreauthItem>(
            [SELECT Id, Quantity FROM CarePreauthItem WHERE Id IN :byItem.keySet()]
        );

        // Units already booked against each authorization line by other active visits
        Map<Id, Decimal> used = new Map<Id, Decimal>();
        for (AggregateResult ar : [
            SELECT Care_Preauth_Item__c item, SUM(Units_Required__c) total
            FROM ServiceAppointment
            WHERE Care_Preauth_Item__c IN :byItem.keySet()
              AND Id NOT IN :checkedIds
              AND StatusCategory NOT IN :INACTIVE_CATEGORIES
            GROUP BY Care_Preauth_Item__c
        ]) {
            used.put((Id) ar.get('item'), (Decimal) ar.get('total'));
        }

        Boolean canOverride = FeatureManagement.checkPermission(OVERRIDE_PERMISSION);
        for (Id itemId : byItem.keySet()) {
            Decimal running = used.containsKey(itemId) && used.get(itemId) != null ? used.get(itemId) : 0;
            CarePreauthItem item = items.get(itemId);
            for (ServiceAppointment sa : byItem.get(itemId)) {
                Decimal requested = sa.Units_Required__c == null ? 0 : sa.Units_Required__c;
                String error = checkUnits(item == null ? null : (Decimal) item.Quantity, running, requested);
                Boolean overridden = canOverride && String.isNotBlank(sa.Authorization_Override_Reason__c);
                if (error != null && !overridden) {
                    sa.addError(error + ' A supervisor with the override permission can book it by entering an Authorization Override Reason.');
                } else {
                    running += requested;
                }
            }
        }
    }

    /** Returns an error message when the request does not fit in the remaining authorized units, otherwise null. */
    public static String checkUnits(Decimal authorized, Decimal alreadyBooked, Decimal requested) {
        if (authorized == null) {
            return 'The linked authorization line has no authorized Quantity recorded.';
        }
        Decimal booked = alreadyBooked == null ? 0 : alreadyBooked;
        Decimal need = requested == null ? 0 : requested;
        Decimal remaining = authorized - booked;
        if (need > remaining) {
            return 'Not enough authorized units: this visit needs ' + need.setScale(2)
                + ' but only ' + remaining.setScale(2) + ' of ' + authorized.setScale(2) + ' remain.';
        }
        return null;
    }

    // ------------------------------------------------------------------
    // REQ 5: double-booking
    // ------------------------------------------------------------------

    /** AssignedResource, before insert/update: a caregiver is being put on a visit. */
    public static void preventDoubleBooking(List<AssignedResource> assignments) {
        Set<Id> saIds = new Set<Id>();
        Set<Id> excludeIds = new Set<Id>();
        for (AssignedResource ar : assignments) {
            saIds.add(ar.ServiceAppointmentId);
            if (ar.Id != null) {
                excludeIds.add(ar.Id);
            }
        }
        Map<Id, ServiceAppointment> sas = new Map<Id, ServiceAppointment>([
            SELECT Id, SchedStartTime, SchedEndTime, Status, StatusCategory
            FROM ServiceAppointment WHERE Id IN :saIds
        ]);

        List<Slot> slots = new List<Slot>();
        for (AssignedResource ar : assignments) {
            ServiceAppointment sa = sas.get(ar.ServiceAppointmentId);
            if (sa == null || isInactive(sa)) {
                continue;
            }
            slots.add(new Slot(ar.ServiceResourceId, sa.Id, sa.SchedStartTime, sa.SchedEndTime, ar));
        }
        checkSlots(slots, excludeIds);
    }

    /** ServiceAppointment, before update: a booked visit is moved to new times. */
    public static void preventDoubleBookingOnReschedule(List<ServiceAppointment> appts, Map<Id, ServiceAppointment> oldMap) {
        Map<Id, ServiceAppointment> moved = new Map<Id, ServiceAppointment>();
        for (ServiceAppointment sa : appts) {
            ServiceAppointment old = oldMap.get(sa.Id);
            if (!isInactive(sa) && (old.SchedStartTime != sa.SchedStartTime || old.SchedEndTime != sa.SchedEndTime)) {
                moved.put(sa.Id, sa);
            }
        }
        if (moved.isEmpty()) {
            return;
        }
        List<Slot> slots = new List<Slot>();
        Set<Id> excludeIds = new Set<Id>();
        for (AssignedResource ar : [
            SELECT Id, ServiceResourceId, ServiceAppointmentId
            FROM AssignedResource WHERE ServiceAppointmentId IN :moved.keySet()
        ]) {
            ServiceAppointment sa = moved.get(ar.ServiceAppointmentId);
            slots.add(new Slot(ar.ServiceResourceId, sa.Id, sa.SchedStartTime, sa.SchedEndTime, sa));
            excludeIds.add(ar.Id);
        }
        checkSlots(slots, excludeIds);
    }

    private static void checkSlots(List<Slot> slots, Set<Id> excludeIds) {
        Set<Id> resourceIds = new Set<Id>();
        Datetime minStart;
        Datetime maxEnd;
        List<Slot> timed = new List<Slot>();
        for (Slot s : slots) {
            if (s.startTime == null || s.endTime == null) {
                continue; // not scheduled yet, nothing to compare
            }
            timed.add(s);
            resourceIds.add(s.resourceId);
            minStart = (minStart == null || s.startTime < minStart) ? s.startTime : minStart;
            maxEnd = (maxEnd == null || s.endTime > maxEnd) ? s.endTime : maxEnd;
        }
        if (timed.isEmpty()) {
            return;
        }
        Integer gap = visitGapMinutes();
        Datetime searchFrom = minStart.addMinutes(-gap);
        Datetime searchTo = maxEnd.addMinutes(gap);

        Map<Id, List<AssignedResource>> existingByResource = new Map<Id, List<AssignedResource>>();
        for (AssignedResource other : [
            SELECT Id, ServiceResourceId, ServiceAppointmentId,
                   ServiceAppointment.AppointmentNumber,
                   ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime
            FROM AssignedResource
            WHERE ServiceResourceId IN :resourceIds
              AND Id NOT IN :excludeIds
              AND ServiceAppointment.StatusCategory NOT IN :INACTIVE_CATEGORIES
              AND ServiceAppointment.SchedStartTime < :searchTo
              AND ServiceAppointment.SchedEndTime > :searchFrom
        ]) {
            if (!existingByResource.containsKey(other.ServiceResourceId)) {
                existingByResource.put(other.ServiceResourceId, new List<AssignedResource>());
            }
            existingByResource.get(other.ServiceResourceId).add(other);
        }

        List<Slot> accepted = new List<Slot>(); // also catches clashes inside the same save
        for (Slot s : timed) {
            String clash;
            if (existingByResource.containsKey(s.resourceId)) {
                for (AssignedResource other : existingByResource.get(s.resourceId)) {
                    Datetime oStart = other.ServiceAppointment.SchedStartTime;
                    Datetime oEnd = other.ServiceAppointment.SchedEndTime;
                    if (other.ServiceAppointmentId != s.appointmentId
                        && overlapsWithGap(s.startTime, s.endTime, oStart, oEnd, gap)) {
                        clash = describeClash(other.ServiceAppointment.AppointmentNumber, s.startTime, s.endTime, oStart, oEnd, gap);
                        break;
                    }
                }
            }
            if (clash == null) {
                for (Slot a : accepted) {
                    if (a.resourceId == s.resourceId && a.appointmentId != s.appointmentId
                        && overlapsWithGap(s.startTime, s.endTime, a.startTime, a.endTime, gap)) {
                        clash = 'another visit in this same save (visits need a ' + gap + '-minute gap).';
                        break;
                    }
                }
            }
            if (clash != null) {
                s.target.addError('Double booking: ' + clash);
            } else {
                accepted.add(s);
            }
        }
    }

    /** Same as overlaps, but each visit also needs gapMinutes clear before and after it. */
    public static Boolean overlapsWithGap(Datetime aStart, Datetime aEnd, Datetime bStart, Datetime bEnd, Integer gapMinutes) {
        if (aStart == null || aEnd == null || bStart == null || bEnd == null) {
            return false;
        }
        Integer g = gapMinutes == null ? 0 : gapMinutes;
        return aStart < bEnd.addMinutes(g) && bStart < aEnd.addMinutes(g);
    }

    /** Explains a clash: a real overlap, or a visit too close to another for check-out and travel. */
    public static String describeClash(String otherNumber, Datetime newStart, Datetime newEnd,
                                       Datetime otherStart, Datetime otherEnd, Integer gapMinutes) {
        String booked = otherNumber + ' (' + otherStart.format('d MMM, h:mm a') + ' - ' + otherEnd.format('h:mm a') + ')';
        if (overlaps(newStart, newEnd, otherStart, otherEnd)) {
            return 'this caregiver is already booked on ' + booked + '.';
        }
        if (newStart >= otherEnd) {
            return 'this caregiver finishes ' + booked + ' and needs a ' + gapMinutes
                + '-minute gap for check-out and travel. They are free again from '
                + otherEnd.addMinutes(gapMinutes).format('h:mm a') + '.';
        }
        return 'this caregiver starts ' + booked + ' and needs a ' + gapMinutes
            + '-minute gap before it. This visit must end by '
            + otherStart.addMinutes(-gapMinutes).format('h:mm a') + '.';
    }

    /** Minimum minutes between two visits of the same caregiver (Booking Setting "Default"; 30 if not set). */
    public static Integer visitGapMinutes() {
        Booking_Setting__mdt setting = Booking_Setting__mdt.getInstance('Default');
        return (setting != null && setting.Visit_Gap_Minutes__c != null) ? setting.Visit_Gap_Minutes__c.intValue() : 30;
    }

    public static Boolean overlaps(Datetime aStart, Datetime aEnd, Datetime bStart, Datetime bEnd) {
        if (aStart == null || aEnd == null || bStart == null || bEnd == null) {
            return false;
        }
        return aStart < bEnd && bStart < aEnd;
    }

    // ------------------------------------------------------------------
    // REQ 11: overtime warning (not a block)
    //   Goes through each caregiver's workweek in time order. The visit during which their total passes
    //   the weekly (or daily) limit, and every later visit that week, gets Overtime Flag = true and an
    //   Overtime Warning message. The whole week is recalculated on every change, so warnings also clear.
    // ------------------------------------------------------------------

    /**
     * Set to true by the Assign Caregiver button after the user clicks "Assign anyway".
     * On the standard New Assigned Resource form the user confirms by ticking Overtime Acknowledged.
     * Otherwise a booking that takes a caregiver over the weekly or daily limit is stopped with
     * an "OVERTIME WARNING – Weekly limit reached" message.
     */
    public static Boolean overtimeConfirmed = false;

    /** AssignedResource before insert/update: stop unconfirmed bookings that pass the overtime limit. */
    public static void checkOvertimeLimit(List<AssignedResource> assignments, Map<Id, AssignedResource> oldMap) {
        if (overtimeConfirmed == true) {
            return;
        }
        List<AssignedResource> toCheck = new List<AssignedResource>();
        Set<Id> saIds = new Set<Id>();
        Set<Id> resourceIds = new Set<Id>();
        Set<Id> excludeIds = new Set<Id>();
        for (AssignedResource ar : assignments) {
            if (ar.Overtime_Acknowledged__c == true) {
                continue; // the user ticked "Overtime Acknowledged" after seeing the warning
            }
            AssignedResource old = oldMap == null ? null : oldMap.get(ar.Id);
            if (old != null && old.ServiceResourceId == ar.ServiceResourceId && old.ServiceAppointmentId == ar.ServiceAppointmentId) {
                continue; // nothing about the booking changed
            }
            toCheck.add(ar);
            saIds.add(ar.ServiceAppointmentId);
            resourceIds.add(ar.ServiceResourceId);
            if (ar.Id != null) {
                excludeIds.add(ar.Id);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }

        OT_Rule__mdt rule = OT_Rule__mdt.getInstance('Default');
        Decimal weeklyLimit = (rule != null && rule.Weekly_Threshold_Hours__c != null) ? rule.Weekly_Threshold_Hours__c : 40;
        Decimal dailyLimit = rule == null ? null : rule.Daily_Threshold_Hours__c;

        Map<Id, ServiceAppointment> visits = new Map<Id, ServiceAppointment>([
            SELECT Id, SchedStartTime, SchedEndTime, Status, StatusCategory
            FROM ServiceAppointment WHERE Id IN :saIds
        ]);
        Map<Id, String> names = new Map<Id, String>();
        for (ServiceResource sr : [SELECT Id, Name FROM ServiceResource WHERE Id IN :resourceIds]) {
            names.put(sr.Id, sr.Name);
        }

        Date first;
        Date last;
        for (ServiceAppointment sa : visits.values()) {
            if (sa.SchedStartTime == null) {
                continue;
            }
            Date w = weekStartOf(sa.SchedStartTime.date());
            first = (first == null || w < first) ? w : first;
            last = (last == null || w > last) ? w : last;
        }
        if (first == null) {
            return; // no scheduled times yet; nothing to measure
        }
        Datetime rangeStart = Datetime.newInstance(first, Time.newInstance(0, 0, 0, 0));
        Datetime rangeEnd = Datetime.newInstance(last.addDays(7), Time.newInstance(0, 0, 0, 0));

        // Hours each caregiver already has per week and per day (other visits)
        Map<String, Decimal> weekTotals = new Map<String, Decimal>();
        Map<String, Decimal> dayTotals = new Map<String, Decimal>();
        for (AssignedResource ar : [
            SELECT ServiceResourceId, ServiceAppointmentId,
                   ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime
            FROM AssignedResource
            WHERE ServiceResourceId IN :resourceIds
              AND Id NOT IN :excludeIds
              AND ServiceAppointment.StatusCategory NOT IN :INACTIVE_CATEGORIES
              AND ServiceAppointment.SchedStartTime >= :rangeStart
              AND ServiceAppointment.SchedStartTime < :rangeEnd
              AND ServiceAppointment.SchedEndTime != null
        ]) {
            Datetime s = ar.ServiceAppointment.SchedStartTime;
            Decimal h = hoursOf(s, ar.ServiceAppointment.SchedEndTime, null, null);
            addTo(weekTotals, ar.ServiceResourceId + '|' + weekStartOf(s.date()), h);
            addTo(dayTotals, ar.ServiceResourceId + '|' + s.date(), h);
        }

        for (AssignedResource ar : toCheck) {
            ServiceAppointment sa = visits.get(ar.ServiceAppointmentId);
            if (sa == null || sa.SchedStartTime == null || sa.SchedEndTime == null || isInactive(sa)) {
                continue;
            }
            Datetime s = sa.SchedStartTime;
            Decimal h = hoursOf(s, sa.SchedEndTime, null, null);
            Date week = weekStartOf(s.date());
            String weekKey = ar.ServiceResourceId + '|' + week;
            String dayKey = ar.ServiceResourceId + '|' + s.date();
            Decimal weekBefore = weekTotals.containsKey(weekKey) ? weekTotals.get(weekKey) : 0;
            Decimal dayBefore = dayTotals.containsKey(dayKey) ? dayTotals.get(dayKey) : 0;
            String who = names.containsKey(ar.ServiceResourceId) ? names.get(ar.ServiceResourceId) : 'This caregiver';
            String howToConfirm = ' To assign anyway, tick "Overtime Acknowledged" on this form and click Save again.';

            if (weekBefore + h > weeklyLimit) {
                ar.addError('OVERTIME WARNING – Weekly limit reached: ' + who + ' already has ' + weekBefore.setScale(1) + ' hrs this week ('
                    + Datetime.newInstance(week, Time.newInstance(12, 0, 0, 0)).format('d MMM') + ' – '
                    + Datetime.newInstance(week.addDays(6), Time.newInstance(12, 0, 0, 0)).format('d MMM') + '). This '
                    + h.setScale(1) + '-hr visit would make ' + (weekBefore + h).setScale(1) + ' hrs, '
                    + (weekBefore + h - weeklyLimit).setScale(1) + ' hrs over the ' + weeklyLimit.setScale(0) + '-hr limit.'
                    + howToConfirm);
            } else if (dailyLimit != null && dayBefore + h > dailyLimit) {
                ar.addError('OVERTIME WARNING – Daily limit reached: ' + who + ' would have ' + (dayBefore + h).setScale(1) + ' hrs on '
                    + s.format('d MMM') + ', over the ' + dailyLimit.setScale(0) + '-hr daily limit.' + howToConfirm);
            } else {
                // count it, so a second booking in the same save is measured correctly
                weekTotals.put(weekKey, weekBefore + h);
                dayTotals.put(dayKey, dayBefore + h);
            }
        }
    }

    // Weeks noted just before caregivers are removed. Field Service may unschedule the visit
    // (clear its times) when its caregiver is removed, so the week can't be read afterwards.
    private static Map<Id, Set<Date>> weeksBeforeDelete = new Map<Id, Set<Date>>();

    /** AssignedResource before delete: remember which caregiver-weeks to recalculate. */
    public static void rememberWeeksBeforeDelete(List<AssignedResource> assignments) {
        Set<Id> saIds = new Set<Id>();
        for (AssignedResource ar : assignments) {
            saIds.add(ar.ServiceAppointmentId);
        }
        Map<Id, ServiceAppointment> visits = new Map<Id, ServiceAppointment>(
            [SELECT Id, SchedStartTime FROM ServiceAppointment WHERE Id IN :saIds AND SchedStartTime != null]);
        for (AssignedResource ar : assignments) {
            ServiceAppointment sa = visits.get(ar.ServiceAppointmentId);
            if (sa != null) {
                addWeek(weeksBeforeDelete, ar.ServiceResourceId, weekStartOf(sa.SchedStartTime.date()));
            }
        }
    }

    /** AssignedResource trigger: caregivers were added to, changed on or removed from visits. */
    public static void flagOvertimeForAssignments(List<AssignedResource> assignments) {
        Set<Id> saIds = new Set<Id>();
        Set<Id> resourceIds = new Set<Id>();
        for (AssignedResource ar : assignments) {
            saIds.add(ar.ServiceAppointmentId);
            resourceIds.add(ar.ServiceResourceId);
        }
        Map<Id, Set<Date>> weeks = new Map<Id, Set<Date>>();
        for (Id resourceId : weeksBeforeDelete.keySet()) {
            for (Date w : weeksBeforeDelete.get(resourceId)) {
                addWeek(weeks, resourceId, w);
            }
        }
        weeksBeforeDelete.clear();
        for (ServiceAppointment sa : [SELECT Id, SchedStartTime FROM ServiceAppointment WHERE Id IN :saIds AND SchedStartTime != null]) {
            for (AssignedResource ar : assignments) {
                if (ar.ServiceAppointmentId == sa.Id) {
                    addWeek(weeks, ar.ServiceResourceId, weekStartOf(sa.SchedStartTime.date()));
                }
            }
        }
        recalculateOvertime(weeks, saIds);
    }

    /** ServiceAppointment trigger: visits were moved or their status changed. */
    public static void flagOvertime(Set<Id> saIds, Map<Id, ServiceAppointment> oldMap) {
        if (saIds == null || saIds.isEmpty()) {
            return;
        }
        Map<Id, Set<Date>> weeks = new Map<Id, Set<Date>>();
        for (AssignedResource ar : [
            SELECT ServiceResourceId, ServiceAppointmentId, ServiceAppointment.SchedStartTime
            FROM AssignedResource WHERE ServiceAppointmentId IN :saIds
        ]) {
            if (ar.ServiceAppointment.SchedStartTime != null) {
                addWeek(weeks, ar.ServiceResourceId, weekStartOf(ar.ServiceAppointment.SchedStartTime.date()));
            }
            ServiceAppointment old = oldMap == null ? null : oldMap.get(ar.ServiceAppointmentId);
            if (old != null && old.SchedStartTime != null) { // the week it moved out of
                addWeek(weeks, ar.ServiceResourceId, weekStartOf(old.SchedStartTime.date()));
            }
        }
        recalculateOvertime(weeks, saIds);
    }

    /** Kept for callers of the earlier version. */
    public static void flagOvertime(Set<Id> saIds) {
        flagOvertime(saIds, null);
    }

    private static void recalculateOvertime(Map<Id, Set<Date>> weeksByResource, Set<Id> alsoCheck) {
        OT_Rule__mdt rule = OT_Rule__mdt.getInstance('Default');
        Decimal weeklyLimit = (rule != null && rule.Weekly_Threshold_Hours__c != null) ? rule.Weekly_Threshold_Hours__c : 40;
        Decimal dailyLimit = rule == null ? null : rule.Daily_Threshold_Hours__c;

        Map<Id, List<String>> warnings = new Map<Id, List<String>>();
        Set<Id> inScope = new Set<Id>(alsoCheck);

        if (!weeksByResource.isEmpty()) {
            Date first;
            Date last;
            for (Set<Date> ws : weeksByResource.values()) {
                for (Date w : ws) {
                    first = (first == null || w < first) ? w : first;
                    last = (last == null || w > last) ? w : last;
                }
            }
            Datetime rangeStart = Datetime.newInstance(first, Time.newInstance(0, 0, 0, 0));
            Datetime rangeEnd = Datetime.newInstance(last.addDays(7), Time.newInstance(0, 0, 0, 0));

            // weekKey -> visits in time order (the query is ordered by start time)
            Map<String, List<AssignedResource>> byWeek = new Map<String, List<AssignedResource>>();
            for (AssignedResource ar : [
                SELECT ServiceResourceId, ServiceResource.Name, ServiceAppointmentId,
                       ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime
                FROM AssignedResource
                WHERE ServiceResourceId IN :weeksByResource.keySet()
                  AND ServiceAppointment.StatusCategory NOT IN :INACTIVE_CATEGORIES
                  AND ServiceAppointment.SchedStartTime >= :rangeStart
                  AND ServiceAppointment.SchedStartTime < :rangeEnd
                  AND ServiceAppointment.SchedEndTime != null
                ORDER BY ServiceAppointment.SchedStartTime
            ]) {
                Date week = weekStartOf(ar.ServiceAppointment.SchedStartTime.date());
                if (!weeksByResource.get(ar.ServiceResourceId).contains(week)) {
                    continue;
                }
                inScope.add(ar.ServiceAppointmentId);
                String key = ar.ServiceResourceId + '|' + week;
                if (!byWeek.containsKey(key)) {
                    byWeek.put(key, new List<AssignedResource>());
                }
                byWeek.get(key).add(ar);
            }

            for (List<AssignedResource> visits : byWeek.values()) {
                Decimal weekTotal = 0;
                Map<Date, Decimal> dayTotals = new Map<Date, Decimal>();
                for (AssignedResource ar : visits) {
                    Datetime s = ar.ServiceAppointment.SchedStartTime;
                    Datetime e = ar.ServiceAppointment.SchedEndTime;
                    Decimal hrs = hoursOf(s, e, null, null);
                    Date day = s.date();
                    Decimal dayBefore = dayTotals.containsKey(day) ? dayTotals.get(day) : 0;
                    Decimal weekBefore = weekTotal;
                    weekTotal += hrs;
                    dayTotals.put(day, dayBefore + hrs);

                    String who = ar.ServiceResource.Name;
                    if (weekTotal > weeklyLimit) {
                        Decimal otHours = weekBefore >= weeklyLimit ? hrs : weekTotal - weeklyLimit;
                        addWarning(warnings, ar.ServiceAppointmentId,
                            'Weekly limit reached: ' + who + ' will have ' + weekTotal.setScale(1)
                            + ' hrs this week, over the ' + weeklyLimit.setScale(0) + '-hr limit. '
                            + otHours.setScale(1) + ' hrs of this visit are overtime.');
                    } else if (dailyLimit != null && dayBefore + hrs > dailyLimit) {
                        addWarning(warnings, ar.ServiceAppointmentId,
                            'Daily limit reached: ' + who + ' will have ' + (dayBefore + hrs).setScale(1)
                            + ' hrs on ' + s.format('d MMM') + ', over the ' + dailyLimit.setScale(0) + '-hr daily limit.');
                    }
                }
            }
        }

        if (inScope.isEmpty()) {
            return;
        }
        List<ServiceAppointment> toUpdate = new List<ServiceAppointment>();
        for (ServiceAppointment sa : [SELECT Id, Overtime_Flag__c, Overtime_Warning__c FROM ServiceAppointment WHERE Id IN :inScope]) {
            Boolean flag = warnings.containsKey(sa.Id);
            String message = flag ? String.join(warnings.get(sa.Id), ' ').abbreviate(255) : null;
            if (sa.Overtime_Flag__c != flag || sa.Overtime_Warning__c != message) {
                toUpdate.add(new ServiceAppointment(Id = sa.Id, Overtime_Flag__c = flag, Overtime_Warning__c = message));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    /** Workweek starts on Monday (same as the Caregiver Availability board). */
    public static Date weekStartOf(Date d) {
        return d.addDays(-Math.mod(Date.newInstance(1900, 1, 1).daysBetween(d), 7)); // 1 Jan 1900 was a Monday
    }

    private static void addWeek(Map<Id, Set<Date>> weeks, Id resourceId, Date week) {
        if (!weeks.containsKey(resourceId)) {
            weeks.put(resourceId, new Set<Date>());
        }
        weeks.get(resourceId).add(week);
    }

    private static void addWarning(Map<Id, List<String>> warnings, Id saId, String message) {
        if (!warnings.containsKey(saId)) {
            warnings.put(saId, new List<String>());
        }
        warnings.get(saId).add(message);
    }

    // ------------------------------------------------------------------
    // helpers
    // ------------------------------------------------------------------
    public static Decimal hoursOf(Datetime startTime, Datetime endTime, Decimal duration, String durationType) {
        if (startTime != null && endTime != null) {
            return (Decimal.valueOf(endTime.getTime() - startTime.getTime()) / 3600000).setScale(2);
        }
        if (duration != null) {
            return (durationType == 'Minutes' ? duration / 60 : duration).setScale(2);
        }
        return 0;
    }

    private static Boolean isInactive(ServiceAppointment sa) {
        return INACTIVE_CATEGORIES.contains(sa.StatusCategory) || INACTIVE_STATUSES.contains(sa.Status);
    }

    private static void addTo(Map<String, Decimal> totals, String key, Decimal value) {
        totals.put(key, (totals.containsKey(key) ? totals.get(key) : 0) + value);
    }

    private class Slot {
        Id resourceId;
        Id appointmentId;
        Datetime startTime;
        Datetime endTime;
        SObject target;
        Slot(Id resourceId, Id appointmentId, Datetime startTime, Datetime endTime, SObject target) {
            this.resourceId = resourceId;
            this.appointmentId = appointmentId;
            this.startTime = startTime;
            this.endTime = endTime;
            this.target = target;
        }
    }
}