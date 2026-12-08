import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import FLAG_FIELD from '@salesforce/schema/ServiceAppointment.Overtime_Flag__c';
import WARNING_FIELD from '@salesforce/schema/ServiceAppointment.Overtime_Warning__c';

/**
 * Yellow banner on a Service Appointment page when assigning the caregiver takes them over
 * the weekly or daily overtime limit (REQ 11). A warning only: the visit is saved normally.
 */
export default class OvertimeWarning extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: [FLAG_FIELD, WARNING_FIELD] })
    record;

    get show() {
        return this.record && this.record.data && getFieldValue(this.record.data, FLAG_FIELD) === true;
    }

    get message() {
        return getFieldValue(this.record.data, WARNING_FIELD) || 'This visit takes the caregiver over the overtime limit.';
    }

    refresh() {
        notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
    }
}