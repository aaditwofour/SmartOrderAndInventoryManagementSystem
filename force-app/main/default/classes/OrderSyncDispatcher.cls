public without sharing class OrderSyncDispatcher {
    @TestVisible private static Boolean enabledForTest;
    @TestVisible private static String namedCredentialForTest;

    public static void enqueueIfEnabled(Set<Id> orderIds) {
        enqueueMatching(orderIds, new Set<String>{ 'Not Synced' });
    }

    /**
     * Re-queues previously failed (or unsynced) processed orders for external sync.
     */
    public static void retryFailedSync(Set<Id> orderIds) {
        enqueueMatching(orderIds, new Set<String>{ 'Failed', 'Not Synced' });
    }

    @AuraEnabled
    public static void retryOrderSync(Id orderId) {
        if (orderId == null) throw new AuraHandledException('Order ID is required.');
        if (!Schema.sObjectType.Sales_Order__c.isAccessible() || !Schema.sObjectType.Sales_Order__c.isUpdateable()) {
            throw new AuraHandledException('You do not have permission to retry order sync.');
        }
        try {
            retryFailedSync(new Set<Id>{ orderId });
        } catch (Exception error) {
            throw new AuraHandledException(error.getMessage());
        }
    }

    private static void enqueueMatching(Set<Id> orderIds, Set<String> eligibleSyncStatuses) {
        if (orderIds == null || orderIds.isEmpty()) return;

        Order_Sync_Settings__mdt settings = Order_Sync_Settings__mdt.getInstance('Default');
        Boolean enabled = settings != null && settings.Enabled__c == true;
        String configuredCredential = settings == null ? null : settings.Named_Credential__c;
        if (Test.isRunningTest() && enabledForTest != null) {
            enabled = enabledForTest;
            configuredCredential = namedCredentialForTest;
        }
        if (!enabled || String.isBlank(configuredCredential)) return;

        String credentialName = configuredCredential.trim();
        if (!Pattern.matches('[A-Za-z][A-Za-z0-9_]*', credentialName)) {
            throw new OrderSyncConfigurationException('The configured Named Credential API name is invalid.');
        }

        List<Id> ids = new List<Id>();
        ids.addAll(orderIds);
        for (Integer offset = 0; offset < ids.size(); offset += 100) {
            List<Id> batchIds = new List<Id>();
            for (Integer i = offset; i < Math.min(offset + 100, ids.size()); i++) batchIds.add(ids[i]);

            List<Sales_Order__c> pendingOrders = [
                SELECT Id, Sync_Status__c
                FROM Sales_Order__c
                WHERE Id IN :batchIds
                    AND Order_Status__c = 'Processing'
                    AND Inventory_Processed__c = true
                    AND Sync_Status__c IN :eligibleSyncStatuses
                FOR UPDATE
            ];
            if (pendingOrders.isEmpty()) continue;

            for (Sales_Order__c orderRecord : pendingOrders) {
                orderRecord.Sync_Status__c = 'Pending';
                orderRecord.Sync_Error__c = null;
            }
            update pendingOrders;

            Set<Id> pendingIds = new Map<Id, Sales_Order__c>(pendingOrders).keySet();
            System.enqueueJob(new OrderSyncQueueable(pendingIds, credentialName));
        }
    }

    public class OrderSyncConfigurationException extends Exception {}
}
