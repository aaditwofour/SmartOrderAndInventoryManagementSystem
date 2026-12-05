import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import createOrder from '@salesforce/apex/OrderCreationController.createOrder';
import getOrderCatalog from '@salesforce/apex/OrderCreationController.getOrderCatalog';

export default class OrderCreator extends NavigationMixin(LightningElement) {
    customerId;
    discountCode = '';
    products = [];
    lines = [];
    searchTerm = '';
    catalogError;
    isLoadingCatalog = false;
    isBusy = false;
    isBrowsing = true;
    nextCartKey = 1;

    connectedCallback() {
        this.loadCatalog();
    }

    async loadCatalog() {
        this.isLoadingCatalog = true;
        this.catalogError = null;
        try {
            const catalog = await getOrderCatalog();
            this.products = catalog.map((product) => this.prepareProduct(product));
        } catch (error) {
            this.catalogError = error?.body?.message || 'Products could not be loaded.';
        } finally {
            this.isLoadingCatalog = false;
        }
    }

    prepareProduct(product) {
        const offers = (product.offers || []).map((offer) => {
            const offerKey = offer.partnerProductId || 'GLOBAL';
            return {
                ...offer,
                offerKey,
                outOfStock: !offer.price || offer.price <= 0 || !offer.availableStock || offer.availableStock < 1,
                buttonClass: 'offer-choice'
            };
        });
        return {
            ...product,
            offers,
            quantity: 0,
            selectedOfferKey: null,
            partnerProductId: null,
            maxQuantity: 0,
            disableQuantity: true,
            minusDisabled: true,
            plusDisabled: true
        };
    }

    get filteredProducts() {
        const search = this.searchTerm.trim().toLowerCase();
        if (!search) return this.products;
        return this.products.filter((product) => [product.name, product.productCode, product.description, product.category]
            .some((value) => (value || '').toLowerCase().includes(search)));
    }

    get hasCatalogProducts() {
        return this.products.length > 0;
    }

    get hasFilteredProducts() {
        return this.filteredProducts.length > 0;
    }

    get selectedProductCount() {
        return this.products.filter((product) => product.quantity > 0).length;
    }

    get cartItemCount() {
        return this.lines.reduce((count, line) => count + line.quantity, 0);
    }

    get checkoutItemCount() {
        return this.cartItemCount + this.products.reduce((count, product) => count + product.quantity, 0);
    }

    get cartLines() {
        return this.lines.map((line) => ({ ...line, lineTotal: line.price * line.quantity }));
    }

    get cartTotal() {
        return this.lines.reduce((total, line) => total + (line.price * line.quantity), 0);
    }

    get checkoutTotal() {
        return this.cartTotal + this.products.reduce(
            (total, product) => total + ((product.selectedPrice || 0) * product.quantity), 0
        );
    }

    get disableAdd() {
        return this.isBusy || !this.customerId || this.selectedProductCount === 0;
    }

    get disableCreate() {
        return this.isBusy || !this.customerId || this.lines.length === 0;
    }

    get disableCheckout() {
        return this.isBusy || this.checkoutItemCount === 0;
    }

    handleCustomerChange(event) {
        this.customerId = event.detail.recordId;
    }

    handleSearchChange(event) {
        this.searchTerm = event.target.value || '';
    }

    handleDiscountCodeChange(event) {
        this.discountCode = (event.target.value || '').trim().toUpperCase();
    }

    handleOfferSelect(event) {
        const productId = event.currentTarget.dataset.productId;
        const offerKey = event.currentTarget.dataset.offerKey;
        this.products = this.products.map((product) => {
            if (product.productId !== productId) return product;
            const offer = product.offers.find((item) => item.offerKey === offerKey);
            if (!offer) return product;
            const maxQuantity = Math.floor(offer.availableStock || 0);
            const quantity = Math.min(product.quantity, maxQuantity);
            return {
                ...product,
                selectedOfferKey: offerKey,
                partnerProductId: offer.partnerProductId,
                selectedSellerName: offer.sellerName,
                selectedPrice: offer.price,
                maxQuantity,
                quantity,
                disableQuantity: maxQuantity < 1,
                minusDisabled: quantity < 1,
                plusDisabled: quantity >= maxQuantity,
                offers: product.offers.map((item) => ({
                    ...item,
                    buttonClass: item.offerKey === offerKey ? 'offer-choice selected' : 'offer-choice'
                }))
            };
        });
    }

    handleQuantityChange(event) {
        this.setQuantity(event.target.dataset.productId, Number(event.target.value));
    }

    increaseQuantity(event) {
        const product = this.products.find((item) => item.productId === event.currentTarget.dataset.productId);
        if (product) this.setQuantity(product.productId, product.quantity + 1);
    }

    decreaseQuantity(event) {
        const product = this.products.find((item) => item.productId === event.currentTarget.dataset.productId);
        if (product) this.setQuantity(product.productId, product.quantity - 1);
    }

    setQuantity(productId, value) {
        this.products = this.products.map((product) => {
            if (product.productId !== productId) return product;
            const quantity = Math.max(0, Math.min(Math.floor(value || 0), product.maxQuantity));
            return {
                ...product,
                quantity,
                minusDisabled: quantity < 1,
                plusDisabled: quantity >= product.maxQuantity
            };
        });
    }

    stageSelectedProducts() {
        const selected = this.products.filter((product) => product.quantity > 0 && product.selectedOfferKey);
        if (!selected.length) return false;

        const selectedModes = new Set(selected.map((product) => product.partnerProductId != null));
        if (selectedModes.size > 1) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Separate inventory orders',
                message: 'Choose store inventory or partner seller offers for one order. These inventory types must be checked out separately.',
                variant: 'error'
            }));
            return false;
        }

        const currentPartnerMode = this.lines.length ? this.lines[0].partnerProductId != null : null;
        if (currentPartnerMode !== null && selected.some((product) => (product.partnerProductId != null) !== currentPartnerMode)) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Separate inventory orders',
                message: 'Store inventory and partner seller items must be submitted as separate orders.',
                variant: 'error'
            }));
            return false;
        }

        const updatedLines = this.lines.map((line) => ({ ...line }));
        selected.forEach((product) => {
            const existing = updatedLines.find((line) => line.productId === product.productId && line.partnerProductId === product.partnerProductId);
            if (existing) {
                existing.quantity += product.quantity;
            } else {
                updatedLines.push({
                    key: this.nextCartKey++,
                    productId: product.productId,
                    productName: product.name,
                    productCode: product.productCode,
                    partnerProductId: product.partnerProductId,
                    sellerName: product.selectedSellerName,
                    price: product.selectedPrice,
                    availableStock: product.maxQuantity,
                    quantity: product.quantity
                });
            }
        });
        if (updatedLines.some((line) => line.quantity > line.availableStock)) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Quantity exceeds stock',
                message: 'Reduce the quantity so it does not exceed the selected seller’s available stock.',
                variant: 'error'
            }));
            return false;
        }
        this.lines = updatedLines;
        return true;
    }

    clearProductQuantities() {
        this.products = this.products.map((product) => ({
            ...product,
            quantity: 0,
            minusDisabled: true,
            plusDisabled: !product.selectedOfferKey || product.maxQuantity < 1
        }));
    }

    handleAddAndNew() {
        if (!this.stageSelectedProducts()) return;
        this.clearProductQuantities();
        this.dispatchEvent(new ShowToastEvent({
            title: 'Items added',
            message: 'The selected products were added to this order.',
            variant: 'success'
        }));
    }

    handleCheckout() {
        if (this.selectedProductCount > 0 && !this.stageSelectedProducts()) return;
        if (!this.lines.length) return;
        this.isBrowsing = false;
    }

    handleBackToCatalog() {
        this.isBrowsing = true;
    }

    handleCancel() {
        this.lines = [];
        this.customerId = null;
        this.discountCode = '';
        this.isBrowsing = true;
        this.clearProductQuantities();
    }

    removeCartLine(event) {
        this.lines = this.lines.filter((line) => line.key !== Number(event.currentTarget.dataset.key));
        if (!this.lines.length) this.isBrowsing = true;
    }

    async handleCreate() {
        this.isBusy = true;
        try {
            const orderId = await createOrder({
                customerId: this.customerId,
                lines: this.lines.map(({ productId, partnerProductId, quantity }) => ({ productId, partnerProductId, quantity })),
                discountCode: this.discountCode || null
            });
            this.dispatchEvent(new ShowToastEvent({
                title: 'Order submitted',
                message: 'The order was created and submitted for processing or approval.',
                variant: 'success'
            }));
            this[NavigationMixin.Navigate]({
                type: 'standard__recordPage',
                attributes: { recordId: orderId, objectApiName: 'Sales_Order__c', actionName: 'view' }
            });
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Could not create order',
                message: error?.body?.message || 'Please check the customer, products, and quantities.',
                variant: 'error'
            }));
        } finally {
            this.isBusy = false;
        }
    }
}
