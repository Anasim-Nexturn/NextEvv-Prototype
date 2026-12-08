import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { RefreshEvent } from 'lightning/refresh';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getContext from '@salesforce/apex/AssignCaregiverController.getContext';
import assign from '@salesforce/apex/AssignCaregiverController.assign';

const BADGES = {
    available: { text: 'Available', css: 'slds-badge slds-theme_success' },
    overtime: { text: 'Overtime warning', css: 'slds-badge slds-theme_warning' },
    busy: { text: 'Busy', css: 'slds-badge slds-theme_error' },
    assigned: { text: 'Already assigned', css: 'slds-badge' }
};

export default class AssignCaregiver extends LightningElement {
    _recordId;
    context;
    candidates = [];
    selectedId;
    loading = true;
    saving = false;
    confirming = false;
    error;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.load();
        }
    }

    load() {
        this.loading = true;
        getContext({ appointmentId: this._recordId })
            .then((ctx) => {
                this.context = ctx;
                this.decorate();
            })
            .catch((e) => {
                this.error = this.messageOf(e);
            })
            .finally(() => {
                this.loading = false;
            });
    }

    decorate() {
        const list = this.context && this.context.candidates ? this.context.candidates : [];
        this.candidates = list.map((c) => ({
            ...c,
            checked: c.resourceId === this.selectedId,
            disabled: !c.selectable,
            badgeText: BADGES[c.status].text,
            badgeClass: BADGES[c.status].css,
            rowClass: c.selectable ? 'row' : 'row row-disabled',
            hoursText: `${c.weekHours} → ${c.hoursAfter}`
        }));
    }

    get selected() {
        return this.candidates.find((c) => c.resourceId === this.selectedId);
    }

    get hasCandidates() {
        return this.candidates.length > 0;
    }

    get assignDisabled() {
        return !this.selectedId || this.saving;
    }

    get assignLabel() {
        const s = this.selected;
        return s ? `Assign ${s.name}` : 'Assign';
    }

    handleSelect(event) {
        this.selectedId = event.target.value;
        this.error = null;
        this.confirming = false;
        this.decorate();
    }

    handleAssign() {
        const s = this.selected;
        if (!s) {
            return;
        }
        if (s.status === 'overtime') {
            this.confirming = true; // show the warning first
            return;
        }
        this.save(false);
    }

    handleAssignAnyway() {
        this.save(true);
    }

    handleBack() {
        this.confirming = false;
    }

    save(overtimeConfirmed) {
        const s = this.selected;
        this.saving = true;
        this.error = null;
        assign({ appointmentId: this._recordId, resourceId: s.resourceId, overtimeConfirmed })
            .then((result) => {
                const overtime = result === 'overtime';
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: overtime ? `${s.name} assigned (overtime)` : `${s.name} assigned`,
                        message: overtime ? s.note : `${this.context.appointmentNumber} is now assigned to ${s.name}.`,
                        variant: overtime ? 'warning' : 'success'
                    })
                );
                notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
                this.dispatchEvent(new RefreshEvent());
                this.close();
            })
            .catch((e) => {
                this.error = this.messageOf(e);
                this.confirming = false;
                this.load(); // someone else may have changed the schedule
            })
            .finally(() => {
                this.saving = false;
            });
    }

    close() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    messageOf(e) {
        if (e && e.body && e.body.message) {
            return e.body.message;
        }
        return e && e.message ? e.message : 'Something went wrong.';
    }
}