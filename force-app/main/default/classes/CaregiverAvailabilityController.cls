/**
 * Data for the Caregiver Availability week board (caregiverAvailability LWC).
 * Reads live records: the caregivers who are members of a service territory and the visits they
 * are assigned to, so the board always reflects the current assignments in the org.
 * "Busy" uses the same rule as the double-booking check: an active visit that overlaps the time,
 * or is closer to it than the minimum gap between visits (check-out and travel).
 * Runs with sharing, so a franchise user only sees caregivers and visits they already have access to.
 */
public with sharing class CaregiverAvailabilityController {

    private static final Set<String> INACTIVE_CATEGORIES = new Set<String>{ 'Canceled', 'CannotComplete' };
    private static final Date KNOWN_MONDAY = Date.newInstance(1900, 1, 1); // 1 Jan 1900 was a Monday
    private static final Decimal NEAR_OVERTIME_MARGIN = 5;                   // warn within 5 hrs of the limit

    public class Option {
        @AuraEnabled public String label;
        @AuraEnabled public String value;
        Option(String label, String value) { this.label = label; this.value = value; }
    }

    public class Slot {
        @AuraEnabled public Id appointmentId;
        @AuraEnabled public String label;     // e.g. "9:00–11:00"
        @AuraEnabled public String title;     // hover text: number, client, subject
        @AuraEnabled public Boolean overlapsCheck = false;
    }

    public class Cell {
        @AuraEnabled public String dayKey;
        @AuraEnabled public Boolean isCheckDay = false;
        @AuraEnabled public List<Slot> slots = new List<Slot>();
    }

    public class Row {
        @AuraEnabled public Id resourceId;
        @AuraEnabled public String name;
        @AuraEnabled public List<Cell> cells = new List<Cell>();
        @AuraEnabled public Decimal weekHours = 0;
        @AuraEnabled public String hoursStatus = 'ok';   // ok | near | over
        @AuraEnabled public String checkStatus;          // free | busy | null when no time is being checked
        @AuraEnabled public String checkDetail;          // which visit makes them busy
        @AuraEnabled public Boolean overtimeIfBooked = false; // free, but booking the checked time passes the limit
    }

    public class Day {
        @AuraEnabled public String key;
        @AuraEnabled public String label;
        @AuraEnabled public Boolean isCheckDay = false;
    }

    public class WeekView {
        @AuraEnabled public String weekStart;
        @AuraEnabled public String weekLabel;
        @AuraEnabled public List<Day> days = new List<Day>();
        @AuraEnabled public List<Row> rows = new List<Row>();
        @AuraEnabled public Decimal overtimeLimit;
        @AuraEnabled public Boolean hasCheck = false;
        @AuraEnabled public String checkLabel;
        @AuraEnabled public Integer freeCount = 0;
        @AuraEnabled public Integer busyCount = 0;
        @AuraEnabled public Integer gapMinutes;
        @AuraEnabled public Integer overtimeIfBookedCount = 0;
    }

    @AuraEnabled(cacheable=true)
    public static List<Option> getTerritories() {
        List<Option> options = new List<Option>();
        for (ServiceTerritory t : [SELECT Id, Name FROM ServiceTerritory WHERE IsActive = true ORDER BY Name LIMIT 500]) {
            options.add(new Option(t.Name, t.Id));
        }
        return options;
    }

    /**
     * @param territoryId  territory whose caregivers to show
     * @param weekOf       any date in the week to show, yyyy-mm-dd (blank = this week)
     * @param checkDate    optional date to check, yyyy-mm-dd
     * @param checkFrom    optional start time to check, HH:mm
     * @param checkTo      optional end time to check, HH:mm
     */
    @AuraEnabled
    public static WeekView getWeek(Id territoryId, String weekOf, String checkDate, String checkFrom, String checkTo) {
        Date monday = mondayOf(String.isBlank(weekOf) ? Date.today() : Date.valueOf(weekOf));
        Datetime weekStart = Datetime.newInstance(monday, Time.newInstance(0, 0, 0, 0));
        Datetime weekEnd = Datetime.newInstance(monday.addDays(7), Time.newInstance(0, 0, 0, 0));

        WeekView view = new WeekView();
        view.weekStart = String.valueOf(monday);
        view.weekLabel = 'Week of ' + weekStart.format('d MMM yyyy');
        OT_Rule__mdt rule = OT_Rule__mdt.getInstance('Default');
        view.gapMinutes = BookingValidationService.visitGapMinutes();
        view.overtimeLimit = (rule != null && rule.Weekly_Threshold_Hours__c != null) ? rule.Weekly_Threshold_Hours__c : 40;

        // Optional "is this caregiver free at ..." window
        Date checkDay;
        Datetime checkStart;
        Datetime checkEnd;
        if (String.isNotBlank(checkDate) && String.isNotBlank(checkFrom) && String.isNotBlank(checkTo)) {
            checkDay = Date.valueOf(checkDate);
            checkStart = Datetime.newInstance(checkDay, parseTime(checkFrom));
            checkEnd = Datetime.newInstance(checkDay, parseTime(checkTo));
            if (checkEnd <= checkStart) {
                throw new AuraHandledException('The "To" time must be later than the "From" time.');
            }
            view.hasCheck = true;
            view.checkLabel = checkStart.format('EEE d MMM yyyy, h:mm a') + ' – ' + checkEnd.format('h:mm a');
        }

        for (Integer i = 0; i < 7; i++) {
            Date d = monday.addDays(i);
            Day day = new Day();
            day.key = String.valueOf(d);
            day.label = Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)).format('EEE d MMM');
            day.isCheckDay = (checkDay == d);
            view.days.add(day);
        }
        if (territoryId == null) {
            return view;
        }

        // Every active caregiver who is a member of the territory during this week, even with nothing booked
        Map<Id, Row> rows = new Map<Id, Row>();
        for (ServiceTerritoryMember m : [
            SELECT ServiceResourceId, ServiceResource.Name
            FROM ServiceTerritoryMember
            WHERE ServiceTerritoryId = :territoryId
              AND ServiceResource.IsActive = true
              AND EffectiveStartDate < :weekEnd
              AND (EffectiveEndDate = null OR EffectiveEndDate >= :weekStart)
            ORDER BY ServiceResource.Name
            LIMIT 500
        ]) {
            if (rows.containsKey(m.ServiceResourceId)) {
                continue;
            }
            Row row = new Row();
            row.resourceId = m.ServiceResourceId;
            row.name = m.ServiceResource.Name;
            for (Day d : view.days) {
                Cell cell = new Cell();
                cell.dayKey = d.key;
                cell.isCheckDay = d.isCheckDay;
                row.cells.add(cell);
            }
            rows.put(row.resourceId, row);
        }

        if (!rows.isEmpty()) {
            Datetime rangeStart = (checkStart != null && checkStart.addMinutes(-view.gapMinutes) < weekStart)
                ? checkStart.addMinutes(-view.gapMinutes) : weekStart;
            Datetime rangeEnd = (checkEnd != null && checkEnd.addMinutes(view.gapMinutes) > weekEnd)
                ? checkEnd.addMinutes(view.gapMinutes) : weekEnd;

            // Their visits anywhere (any territory): a caregiver busy elsewhere is still busy
            for (AssignedResource ar : [
                SELECT ServiceResourceId, ServiceAppointmentId,
                       ServiceAppointment.AppointmentNumber, ServiceAppointment.Subject,
                       ServiceAppointment.Account.Name,
                       ServiceAppointment.SchedStartTime, ServiceAppointment.SchedEndTime
                FROM AssignedResource
                WHERE ServiceResourceId IN :rows.keySet()
                  AND ServiceAppointment.StatusCategory NOT IN :INACTIVE_CATEGORIES
                  AND ServiceAppointment.SchedStartTime < :rangeEnd
                  AND ServiceAppointment.SchedEndTime > :rangeStart
                ORDER BY ServiceAppointment.SchedStartTime
            ]) {
                Row row = rows.get(ar.ServiceResourceId);
                ServiceAppointment sa = ar.ServiceAppointment;
                Datetime s = sa.SchedStartTime;
                Datetime e = sa.SchedEndTime;
                String client = sa.Account == null ? null : sa.Account.Name;
                String title = sa.AppointmentNumber
                    + (client == null ? '' : ' · ' + client)
                    + (String.isBlank(sa.Subject) ? '' : ' · ' + sa.Subject);

                Boolean overlapsCheck = checkStart != null
                    && BookingValidationService.overlapsWithGap(checkStart, checkEnd, s, e, view.gapMinutes);
                if (overlapsCheck && row.checkStatus != 'busy') {
                    row.checkStatus = 'busy';
                    row.checkDetail = 'Not available: ' + BookingValidationService.describeClash(
                        title, checkStart, checkEnd, s, e, view.gapMinutes);
                }

                if (s >= weekStart && s < weekEnd) {
                    Slot slot = new Slot();
                    slot.appointmentId = sa.Id;
                    slot.label = s.format('H:mm') + '–' + e.format('H:mm');
                    slot.title = title;
                    slot.overlapsCheck = overlapsCheck;
                    Integer index = monday.daysBetween(s.date());
                    if (index >= 0 && index < 7) {
                        row.cells[index].slots.add(slot);
                    }
                    row.weekHours += Decimal.valueOf(e.getTime() - s.getTime()) / 3600000;
                }
            }
        }

        Boolean checkInThisWeek = checkDay != null && checkDay >= monday && checkDay < monday.addDays(7);
        Decimal checkHours = checkStart == null ? 0 : Decimal.valueOf(checkEnd.getTime() - checkStart.getTime()) / 3600000;

        for (Row row : rows.values()) {
            if (row.weekHours > view.overtimeLimit) {
                row.hoursStatus = 'over';
            } else if (row.weekHours >= view.overtimeLimit - NEAR_OVERTIME_MARGIN) {
                row.hoursStatus = 'near';
            }
            if (view.hasCheck) {
                if (row.checkStatus == null) {
                    row.checkStatus = 'free';
                    view.freeCount++;
                    // REQ 11 warning before hiring: free, but this booking would take them over the weekly limit
                    Decimal projected = row.weekHours + checkHours;
                    if (checkInThisWeek && projected > view.overtimeLimit) {
                        row.overtimeIfBooked = true;
                        view.overtimeIfBookedCount++;
                        row.checkDetail = 'Free, but weekly limit reached: ' + row.weekHours.setScale(1) + ' hrs booked this week + '
                            + checkHours.setScale(1) + ' hrs = ' + projected.setScale(1) + ' hrs, which is '
                            + (projected - view.overtimeLimit).setScale(1) + ' hrs over the ' + view.overtimeLimit.setScale(0)
                            + '-hr limit. You can still book; it will be flagged as overtime.';
                    }
                } else {
                    view.busyCount++;
                }
            }
            row.weekHours = row.weekHours.setScale(1);
            view.rows.add(row);
        }
        return view;
    }

    public static Date mondayOf(Date d) {
        Integer offset = Math.mod(KNOWN_MONDAY.daysBetween(d), 7);
        return d.addDays(-offset);
    }

    private static Time parseTime(String hhmm) {
        List<String> parts = hhmm.trim().split(':');
        return Time.newInstance(Integer.valueOf(parts[0]), Integer.valueOf(parts[1]), 0, 0);
    }
}