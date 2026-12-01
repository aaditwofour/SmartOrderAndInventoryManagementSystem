
import { LightningElement, wire } from 'lwc';
import getCustomers from
    '@salesforce/apex/CustomerDirectoryController.getCustomers';
import { NavigationMixin } from 'lightning/navigation';

const COLUMNS = [
    { label: 'Customer Name', fieldName: 'recordName' },
    { label: 'Type', fieldName: 'recordType' },
    { label: 'Email', fieldName: 'email', type: 'email' },
    { label: 'Phone', fieldName: 'phone', type: 'phone' },
    { label: 'Company / Location', fieldName: 'company' },
    {
        type: 'action',
        typeAttributes: {
            rowActions: [
                { label: 'View Record', name: 'view' }
            ]
        }
    }
];

export default class CustomerDirectory extends NavigationMixin(
    LightningElement
) {
    columns = COLUMNS;
    customers = [];
    searchTerm = '';
    error;

    @wire(getCustomers)
    wiredCustomers({ data, error }) {
        if (data) {
            this.customers = data;
            this.error = undefined;
        } else if (error) {
            this.error = error;
            this.customers = [];
        }
    }

    get filteredCustomers() {
        const term = this.searchTerm.toLowerCase();

        return this.customers.filter(customer =>
            [
                customer.recordName,
                customer.recordType,
                customer.email,
                customer.phone,
                customer.company
            ].some(value =>
                (value || '').toLowerCase().includes(term)
            )
        );
    }

    handleSearch(event) {
        this.searchTerm = event.target.value || '';
    }

    handleRowAction(event) {
        const actionName = event.detail.action.name;
        const row = event.detail.row;

        if (actionName === 'view') {
            const objectApiName =
                row.recordType === 'Company'
                    ? 'Account'
                    : row.recordType === 'Individual'
                        ? 'Contact'
                        : 'Customer__c';

            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: {
                    recordId: row.recordId,
                    objectApiName: objectApiName,
                    actionName: 'view'
                }
            });
        }
    }
}
