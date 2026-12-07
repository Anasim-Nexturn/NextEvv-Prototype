import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getTerritories from '@salesforce/apex/CaregiverAvailabilityController.getTerritories';
import getWeek from '@salesforce/apex/CaregiverAvailabilityController.getWeek';

function isoDate(d) {
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

function addDays(iso, days) {
    const [y, m, d] = iso.split('-').map(Number);
    return isoDate(new Date(y, m - 1, d + days));
}

export default class CaregiverAvailability extends NavigationMixin(LightningElement) {
    territoryOptions = [];
    territoryId;
    weekOf = isoDate(new Date());
    checkDate;
    checkFrom;
    checkTo;
    view;
    error;
    loading = false;

    @wire(getTerritories)
    wiredTerritories({ data, error }) {
        if (data) {
            this.territoryOptions = data;
            if (!this.territoryId && data.length) {
                const austin = data.find((o) => /austin/i.test(o.label));
                this.territoryId = (austin || data[0]).value;
                this.load();
            }
        } else if (error) {
            this.error = this.messageOf(error);
        }
    }

    // ---------- actions ----------
    handleTerritory(event) {
        this.territoryId = event.detail.value;
        this.load();
    }

    previousWeek() {
        this.weekOf = addDays(this.view ? this.view.weekStart : this.weekOf, -7);
        this.load();
    }

    thisWeek() {
        this.weekOf = isoDate(new Date());
        this.load();
    }

    nextWeek() {
        this.weekOf = addDays(this.view ? this.view.weekStart : this.weekOf, 7);
        this.load();
    }

    handleCheckDate(event) {
        this.checkDate = event.detail.value;
    }

    handleCheckFrom(event) {
        this.checkFrom = event.detail.value ? event.detail.value.slice(0, 5) : null;
    }

    handleCheckTo(event) {
        this.checkTo = event.detail.value ? event.detail.value.slice(0, 5) : null;
    }

    runCheck() {
        if (!this.checkDate || !this.checkFrom || !this.checkTo) {
            this.error = 'Pick a date, a From time and a To time to check.';
            return;
        }
        this.weekOf = this.checkDate; // jump to the week of the date being checked
        this.load();
    }

    clearCheck() {
        this.checkDate = null;
        this.checkFrom = null;
        this.checkTo = null;
        this.load();
    }

    refresh() {
        this.load();
    }

    openVisit(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: event.currentTarget.dataset.id, objectApiName: 'ServiceAppointment', actionName: 'view' }
        });
    }

    // ---------- data ----------
    load() {
        if (!this.territoryId) {
            return;
        }
        this.loading = true;
        this.error = null;
        getWeek({
            territoryId: this.territoryId,
            weekOf: this.weekOf,
            checkDate: this.checkDate,
            checkFrom: this.checkFrom,
            checkTo: this.checkTo
        })
            .then((result) => {
                this.view = this.decorate(result);
            })
            .catch((err) => {
                this.error = this.messageOf(err);
            })
            .finally(() => {
                this.loading = false;
            });
    }

    decorate(view) {
        const days = view.days.map((d) => ({
            ...d,
            headerClass: d.isCheckDay ? 'day-col check-day' : 'day-col'
        }));
        const rows = view.rows.map((row) => {
            const cells = row.cells.map((cell) => {
                let cssClass = 'cell';
                if (view.hasCheck && cell.isCheckDay) {
                    cssClass += row.checkStatus === 'busy' ? ' cell-busy' : row.overtimeIfBooked ? ' cell-warn' : ' cell-free';
                }
                return {
                    ...cell,
                    cssClass,
                    isEmpty: cell.slots.length === 0,
                    slots: cell.slots.map((s) => ({ ...s, cssClass: s.overlapsCheck ? 'slot slot-clash' : 'slot' }))
                };
            });
            return {
                ...row,
                cells,
                showCheck: view.hasCheck,
                badgeText: row.checkStatus === 'busy' ? 'Busy' : row.overtimeIfBooked ? 'Free – overtime' : 'Free',
                badgeClass: row.checkStatus === 'busy'
                    ? 'slds-badge slds-theme_error'
                    : row.overtimeIfBooked ? 'slds-badge slds-theme_warning' : 'slds-badge slds-theme_success',
                showWarning: row.overtimeIfBooked,
                hoursClass: `hrs-col hrs-${row.hoursStatus}`,
                hoursNote: row.hoursStatus === 'over' ? ' over limit' : row.hoursStatus === 'near' ? ' near limit' : ''
            };
        });
        return { ...view, days, rows, hasRows: rows.length > 0 };
    }

    messageOf(err) {
        if (err && err.body && err.body.message) {
            return err.body.message;
        }
        return err && err.message ? err.message : 'Something went wrong loading availability.';
    }

    get weekLabel() {
        return this.view ? this.view.weekLabel : '';
    }
}