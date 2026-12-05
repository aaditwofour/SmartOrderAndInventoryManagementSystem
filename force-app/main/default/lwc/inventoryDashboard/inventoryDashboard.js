import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getLowStockProducts from '@salesforce/apex/OrderInventoryDashboardController.getLowStockProducts';
import getOrderStatusSummary from '@salesforce/apex/OrderInventoryDashboardController.getOrderStatusSummary';
import getInventoryForecast from '@salesforce/apex/OrderInventoryDashboardController.getInventoryForecast';
import getBusinessMetrics from '@salesforce/apex/OrderInventoryDashboardController.getBusinessMetrics';

const PRODUCT_COLUMNS = [
    { label: 'Product', fieldName: 'name' },
    { label: 'Code', fieldName: 'productCode' },
    { label: 'Available', fieldName: 'availableQuantity', type: 'number' },
    { label: 'Reorder At', fieldName: 'reorderLevel', type: 'number' }
];

const ORDER_COLUMNS = [
    { label: 'Status', fieldName: 'status' },
    { label: 'Orders', fieldName: 'orderCount', type: 'number' },
    { label: 'Total Value', fieldName: 'orderTotal', type: 'currency' }
];

const FORECAST_COLUMNS = [
    { label: 'Product', fieldName: 'productName' },
    { label: 'SKU', fieldName: 'productCode' },
    { label: 'Inventory', fieldName: 'inventorySource' },
    { label: 'Partner', fieldName: 'partnerName' },
    { label: 'Units sold', fieldName: 'unitsSold', type: 'number' },
    { label: 'Daily avg.', fieldName: 'averageDailySales', type: 'number', typeAttributes: { maximumFractionDigits: 2 } },
    { label: 'Available', fieldName: 'availableStock', type: 'number' },
    { label: 'Days to stockout', fieldName: 'daysUntilStockout', type: 'number' },
    { label: 'Reorder qty.', fieldName: 'suggestedReorderQuantity', type: 'number' },
    { label: 'Status', fieldName: 'stockStatus' }
];
const MONTHLY_COLUMNS = [
    { label: 'Month', fieldName: 'label' },
    { label: 'Net sales', fieldName: 'value', type: 'currency' },
    { label: 'Orders', fieldName: 'count', type: 'number' }
];
const PRODUCT_SALES_COLUMNS = [
    { label: 'Product', fieldName: 'label' },
    { label: 'Units sold', fieldName: 'value', type: 'number' },
    { label: 'Sales', fieldName: 'secondaryValue', type: 'currency' }
];
const PARTNER_COLUMNS = [
    { label: 'Partner', fieldName: 'label' },
    { label: 'Net sales', fieldName: 'value', type: 'currency' },
    { label: 'Units', fieldName: 'secondaryValue', type: 'number' },
    { label: 'Order lines', fieldName: 'count', type: 'number' }
];
const DISCOUNT_COLUMNS = [
    { label: 'Code', fieldName: 'label' },
    { label: 'Net sales', fieldName: 'value', type: 'currency' },
    { label: 'Estimated savings', fieldName: 'secondaryValue', type: 'currency' },
    { label: 'Orders', fieldName: 'count', type: 'number' }
];

export default class InventoryDashboard extends LightningElement {
    productColumns = PRODUCT_COLUMNS;
    orderColumns = ORDER_COLUMNS;
    forecastColumns = FORECAST_COLUMNS;
    monthlyColumns = MONTHLY_COLUMNS;
    productSalesColumns = PRODUCT_SALES_COLUMNS;
    partnerColumns = PARTNER_COLUMNS;
    discountColumns = DISCOUNT_COLUMNS;
    periodDays = 30;
    periodOptions = [
        { label: '7 days', value: 7 }, { label: '30 days', value: 30 },
        { label: '90 days', value: 90 }, { label: '180 days', value: 180 },
        { label: '365 days', value: 365 }
    ];
    lowStockProducts;
    orderStatusSummary;
    lowStockError;
    orderStatusError;
    forecastRows;
    forecastError;
    businessMetrics = { netSales: 0, processedOrders: 0, inventoryValue: 0, discountOrders: 0, discountSavings: 0, monthlySales: [], topProducts: [], partnerPerformance: [], discountPerformance: [] };
    businessMetricsError;
    lowStockWire;
    orderStatusWire;
    forecastWire;
    businessMetricsWire;

    @wire(getLowStockProducts)
    wiredLowStock(result) {
        this.lowStockWire = result;
        if (result.data) {
            this.lowStockProducts = result.data;
            this.lowStockError = undefined;
        } else if (result.error) {
            this.lowStockProducts = undefined;
            this.lowStockError = result.error?.body?.message || 'Low-stock data could not be loaded.';
        }
    }

    @wire(getOrderStatusSummary)
    wiredOrderStatus(result) {
        this.orderStatusWire = result;
        if (result.data) {
            this.orderStatusSummary = result.data;
            this.orderStatusError = undefined;
        } else if (result.error) {
            this.orderStatusSummary = undefined;
            this.orderStatusError = result.error?.body?.message || 'Order status data could not be loaded.';
        }
    }

    @wire(getInventoryForecast, { requestedDays: '$periodDays' })
    wiredForecast(result) {
        this.forecastWire = result;
        if (result.data) {
            this.forecastRows = result.data;
            this.forecastError = undefined;
        } else if (result.error) {
            this.forecastRows = undefined;
            this.forecastError = result.error?.body?.message || 'Demand forecast could not be loaded.';
        }
    }

    @wire(getBusinessMetrics, { requestedDays: '$periodDays' })
    wiredBusinessMetrics(result) {
        this.businessMetricsWire = result;
        if (result.data) {
            this.businessMetrics = result.data;
            this.businessMetricsError = undefined;
        } else if (result.error) {
            this.businessMetricsError = result.error?.body?.message || 'Business metrics could not be loaded.';
        }
    }

    get isLoading() {
        return !this.lowStockWire || !this.orderStatusWire || !this.forecastWire || !this.businessMetricsWire;
    }

    get hasLowStockProducts() {
        return Boolean(this.lowStockProducts?.length);
    }

    get hasOrderStatuses() {
        return Boolean(this.orderStatusSummary?.length);
    }

    get hasForecast() {
        return Boolean(this.forecastRows?.length);
    }

    get monthlySales() { return this.businessMetrics?.monthlySales || []; }
    get topProducts() { return this.businessMetrics?.topProducts || []; }
    get partnerPerformance() { return this.businessMetrics?.partnerPerformance || []; }
    get discountPerformance() { return this.businessMetrics?.discountPerformance || []; }

    handlePeriodChange(event) {
        this.periodDays = Number(event.detail.value);
    }

    async handleRefresh() {
        await Promise.all([
            this.lowStockWire && refreshApex(this.lowStockWire),
            this.orderStatusWire && refreshApex(this.orderStatusWire),
            this.forecastWire && refreshApex(this.forecastWire),
            this.businessMetricsWire && refreshApex(this.businessMetricsWire)
        ]);
    }
}
