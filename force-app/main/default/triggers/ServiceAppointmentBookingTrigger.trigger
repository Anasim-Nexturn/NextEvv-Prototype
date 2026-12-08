trigger ServiceAppointmentBookingTrigger on ServiceAppointment (before insert, before update, after update) {
    if (Trigger.isBefore) {
        BookingValidationService.validateAuthorizations(Trigger.new, Trigger.oldMap);
        if (Trigger.isUpdate) {
            BookingValidationService.preventDoubleBookingOnReschedule(Trigger.new, Trigger.oldMap);
        }
    } else {
        // Re-check overtime only when a visit moves or its status changes (not on our own warning update)
        Set<Id> changed = new Set<Id>();
        for (ServiceAppointment sa : Trigger.new) {
            ServiceAppointment old = Trigger.oldMap.get(sa.Id);
            if (old.SchedStartTime != sa.SchedStartTime || old.SchedEndTime != sa.SchedEndTime || old.Status != sa.Status) {
                changed.add(sa.Id);
            }
        }
        BookingValidationService.flagOvertime(changed, Trigger.oldMap);
    }
}