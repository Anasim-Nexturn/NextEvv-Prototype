import { LightningElement, api, wire } from 'lwc';
import getCaregivers from '@salesforce/apex/OfficeCaregiversController.getCaregivers';

const COLUMNS = [
    {
        label: 'Caregiver',
        fieldName: 'link',
        type: 'url',
        typeAttributes: { label: { fieldName: 'name' }, target: '_self' }
    },
    { label: 'Territory', fieldName: 'territory' },
    { label: 'Membership', fieldName: 'membership', initialWidth: 120 },
    {
        label: 'Certifications',
        fieldName: 'certifications',
        wrapText: true,
        cellAttributes: { class: { fieldName: 'certClass' }, iconName: { fieldName: 'certIcon' } }
    },
    { label: 'Availability', fieldName: 'status', wrapText: true }
];

export default class OfficeCaregivers extends LightningElement {
    @api recordId;
    columns = COLUMNS;
    rows = [];
    error;

    @wire(getCaregivers, { officeId: '$recordId' })
    wiredCaregivers({ data, error }) {
        if (data) {
            this.rows = data.map((c) => ({
                ...c,
                key: c.resourceId + c.territory,
                link: '/lightning/r/ServiceResource/' + c.resourceId + '/view',
                certClass: c.hasExpired ? 'slds-text-color_error' : '',
                certIcon: c.hasExpired ? 'utility:warning' : ''
            }));
            this.error = undefined;
        } else if (error) {
            this.rows = [];
            this.error = error.body ? error.body.message : 'Could not load caregivers.';
        }
    }

    get title() {
        return 'Caregivers (' + this.rows.length + ')';
    }

    get hasRows() {
        return this.rows.length > 0;
    }
}
