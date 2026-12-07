trigger AssignedResourceBookingTrigger on AssignedResource (before insert, before update, before delete, after insert, after update, after delete) {
    if (Trigger.isBefore) {
        if (Trigger.isDelete) {
            // Note the visit's week now: Field Service may clear the visit's times once its caregiver is removed
            BookingValidationService.rememberWeeksBeforeDelete(Trigger.old);
        } else {
            BookingValidationService.preventDoubleBooking(Trigger.new);
            // Overtime needs confirming in Assign Caregiver; elsewhere it is stopped with a "Weekly limit reached" message
            BookingValidationService.checkOvertimeLimit(Trigger.new, Trigger.oldMap);
        }
        return;
    }
    // Recalculate the overtime warning for the caregivers' whole week
    BookingValidationService.flagOvertimeForAssignments(Trigger.isDelete ? Trigger.old : Trigger.new);
}