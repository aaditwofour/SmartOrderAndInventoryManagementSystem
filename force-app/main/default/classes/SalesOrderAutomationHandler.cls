public with sharing class SalesOrderAutomationHandler {
    @TestVisible private static Integer submissionEmailsBuilt = 0;
    @TestVisible private static Boolean submissionEmailAccepted = false;
    @TestVisible private static Integer decisionEmailsBuilt = 0;
    @TestVisible private static Boolean decisionEmailAccepted = false;

    public static void beforeUpdate(List<Sales_Order__c> records, Map<Id, Sales_Order__c> oldMap) {
        Set<Id> discountChangedOrderIds = new Set<Id>();
        for (Sales_Order__c orderRecord : records) {
            Sales_Order__c prior = oldMap.get(orderRecord.Id);
            if (prior.Order_Status__c != 'Draft' && orderRecord.Inventory_Source__c != prior.Inventory_Source__c) {
                orderRecord.addError('The inventory source cannot be changed after an order is submitted.');
            }
            if (orderRecord.Discount_Percent__c != prior.Discount_Percent__c) discountChangedOrderIds.add(orderRecord.Id);
            if (orderRecord.Order_Status__c == 'Submitted' && prior.Order_Status__c == 'Draft') {
                if (orderRecord.Order_Total__c == null || orderRecord.Order_Total__c <= 0) {
                    orderRecord.addError('Add at least one order item with a positive total before submitting.');
                    continue;
                }
                orderRecord.Approval_Status__c = 'Not Required';
                orderRecord.Order_Status__c = 'Approved';
            }

            if (prior.Order_Status__c == 'Draft'
                && orderRecord.Order_Status__c != 'Draft'
                && orderRecord.Discount_Percent__c != prior.Discount_Percent__c) {
                orderRecord.addError('Save the partner discount before submitting the order so discounted line totals can be recalculated.');
            }

            if (orderRecord.Approval_Status__c != prior.Approval_Status__c) {
                if (orderRecord.Approval_Status__c == 'Approved') orderRecord.Order_Status__c = 'Approved';
                if (orderRecord.Approval_Status__c == 'Rejected') orderRecord.Order_Status__c = 'Rejected';
            }

            Boolean cancellingProcessedOrder = InventoryProcessingService.isRestoringInventory
                && prior.Inventory_Processed__c == true
                && orderRecord.Order_Status__c == 'Cancelled';
            if (prior.Inventory_Processed__c == true && orderRecord.Inventory_Processed__c != true && !cancellingProcessedOrder) {
                orderRecord.addError('Processed inventory cannot be reset.');
            }
            if (prior.Inventory_Processed__c == true
                && orderRecord.Order_Status__c != prior.Order_Status__c
                && !(prior.Order_Status__c == 'Processing' && (orderRecord.Order_Status__c == 'Completed' || orderRecord.Order_Status__c == 'Cancelled'))) {
                orderRecord.addError('The status of an order cannot be changed after inventory is processed.');
            }
        }
        if (!discountChangedOrderIds.isEmpty()) {
            for (Order_Item__c item : [SELECT Sales_Order__c FROM Order_Item__c WHERE Sales_Order__c IN :discountChangedOrderIds LIMIT 1000]) {
                for (Sales_Order__c orderRecord : records) {
                    if (orderRecord.Id == item.Sales_Order__c) {
                        orderRecord.addError('Set the partner discount before adding order items. To change a discount, update the draft order before adding its items.');
                        break;
                    }
                }
            }
        }
    }

    public static void afterUpdate(List<Sales_Order__c> records, Map<Id, Sales_Order__c> oldMap) {
        Set<Id> approvedOrderIds = new Set<Id>();
        Set<Id> newlyProcessedOrderIds = new Set<Id>();
        Set<Id> submittedOrderIds = new Set<Id>();
        Set<Id> legacyDecisionNotificationOrderIds = new Set<Id>();
        Set<Id> cancelledProcessedOrderIds = new Set<Id>();
        for (Sales_Order__c orderRecord : records) {
            Sales_Order__c prior = oldMap.get(orderRecord.Id);
            if (prior.Order_Status__c == 'Draft' && orderRecord.Order_Status__c != 'Draft') submittedOrderIds.add(orderRecord.Id);
            if (prior.Approval_Status__c == 'Pending'
                && (orderRecord.Approval_Status__c == 'Approved' || orderRecord.Approval_Status__c == 'Rejected')) {
                legacyDecisionNotificationOrderIds.add(orderRecord.Id);
            }
            if (orderRecord.Order_Status__c == 'Approved' && orderRecord.Inventory_Processed__c != true) {
                approvedOrderIds.add(orderRecord.Id);
            }
            if (orderRecord.Order_Status__c == 'Cancelled'
                && prior.Order_Status__c != 'Cancelled'
                && orderRecord.Inventory_Processed__c == true) {
                cancelledProcessedOrderIds.add(orderRecord.Id);
            }
            if (orderRecord.Order_Status__c == 'Processing'
                && orderRecord.Inventory_Processed__c == true
                && (prior == null || prior.Inventory_Processed__c != true)
                && orderRecord.Sync_Status__c == 'Not Synced') {
                newlyProcessedOrderIds.add(orderRecord.Id);
            }
        }
        if (!submittedOrderIds.isEmpty()) sendSubmissionEmails(submittedOrderIds);
        if (!legacyDecisionNotificationOrderIds.isEmpty()) sendApprovalDecisionEmails(legacyDecisionNotificationOrderIds);
        if (!cancelledProcessedOrderIds.isEmpty()) InventoryProcessingService.restoreInventoryForCancelledOrders(cancelledProcessedOrderIds);
        if (!approvedOrderIds.isEmpty()) InventoryProcessingService.processApprovedOrders(approvedOrderIds);
        if (!newlyProcessedOrderIds.isEmpty()) OrderSyncDispatcher.enqueueIfEnabled(newlyProcessedOrderIds);
    }

    private static void sendSubmissionEmails(Set<Id> orderIds) {
        List<Sales_Order__c> orders = [SELECT Name, Order_Total__c, Approval_Status__c, Customer__r.Name, Customer__r.Email__c FROM Sales_Order__c WHERE Id IN :orderIds];
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
        for (Sales_Order__c orderRecord : orders) {
            if (String.isBlank(orderRecord.Customer__r.Email__c)) continue;
            Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
            message.setToAddresses(new String[] { orderRecord.Customer__r.Email__c });
            message.setSubject('Field & Form order ' + orderRecord.Name + ' received');
            message.setPlainTextBody('Hello ' + orderRecord.Customer__r.Name + ',\n\nWe received your order ' + orderRecord.Name + ' for ' + String.valueOf(orderRecord.Order_Total__c) + '. Approval status: ' + orderRecord.Approval_Status__c + '.\n\nThank you,\nField & Form');
            message.setSaveAsActivity(false);
            messages.add(message);
        }
        submissionEmailsBuilt += messages.size();
        if (!messages.isEmpty()) {
            Messaging.SendEmailResult[] results = Messaging.sendEmail(messages, false);
            submissionEmailAccepted = results.size() == messages.size();
            for (Messaging.SendEmailResult result : results) {
                if (!result.isSuccess()) {
                    List<String> errors = new List<String>();
                    for (Messaging.SendEmailError error : result.getErrors()) errors.add(error.getMessage());
                    throw new EmailSendException(String.join(errors, '; '));
                }
            }
        }
    }

    private static void sendApprovalDecisionEmails(Set<Id> orderIds) {
        List<Sales_Order__c> orders = [
            SELECT Name, Order_Total__c, Approval_Status__c, Order_Status__c, Customer__r.Name, Customer__r.Email__c
            FROM Sales_Order__c
            WHERE Id IN :orderIds
        ];
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
        for (Sales_Order__c orderRecord : orders) {
            if (orderRecord.Customer__r == null || String.isBlank(orderRecord.Customer__r.Email__c)) continue;
            Boolean approved = orderRecord.Approval_Status__c == 'Approved';
            Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
            message.setToAddresses(new String[] { orderRecord.Customer__r.Email__c });
            message.setSubject('Field & Form order ' + orderRecord.Name + (approved ? ' approved' : ' update'));
            message.setPlainTextBody(
                'Hello ' + orderRecord.Customer__r.Name + ',\n\n'
                + 'Your order ' + orderRecord.Name + ' for ' + String.valueOf(orderRecord.Order_Total__c)
                + ' was ' + (approved ? 'approved and queued for processing.' : 'not approved (status: ' + orderRecord.Order_Status__c + ').')
                + '\n\nThank you,\nField & Form'
            );
            message.setSaveAsActivity(false);
            messages.add(message);
        }
        decisionEmailsBuilt += messages.size();
        if (!messages.isEmpty()) {
            Messaging.SendEmailResult[] results = Messaging.sendEmail(messages, false);
            decisionEmailAccepted = results.size() == messages.size();
            for (Messaging.SendEmailResult result : results) {
                if (!result.isSuccess()) {
                    List<String> errors = new List<String>();
                    for (Messaging.SendEmailError error : result.getErrors()) errors.add(error.getMessage());
                    throw new EmailSendException(String.join(errors, '; '));
                }
            }
        }
    }

    public class EmailSendException extends Exception {}
}
