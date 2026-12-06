public with sharing class DispatchAuditQueueable implements Queueable {
    private Set<Id> serviceRequestIds;

    public DispatchAuditQueueable(Set<Id> serviceRequestIds) {
        this.serviceRequestIds = serviceRequestIds == null
            ? new Set<Id>()
            : new Set<Id>(serviceRequestIds);
    }

    public void execute(QueueableContext context) {
        if (serviceRequestIds.isEmpty()) {
            System.debug(LoggingLevel.INFO, 'Dispatch audit completed with no request IDs.');
            return;
        }

        List<Service_Request__c> requests = [
            SELECT Id, Name, Request_Status__c, Priority__c, Service_Category__c
            FROM Service_Request__c
            WHERE Id IN :serviceRequestIds
            ORDER BY Id
        ];

        List<String> auditEntries = new List<String>();
        for (Service_Request__c requestRecord : requests) {
            auditEntries.add(JSON.serialize(new Map<String, Object>{
                'requestId' => requestRecord.Id,
                'name' => requestRecord.Name,
                'status' => requestRecord.Request_Status__c,
                'priority' => requestRecord.Priority__c,
                'serviceCategory' => requestRecord.Service_Category__c
            }));
        }

        System.debug(LoggingLevel.INFO, 'Dispatch audit snapshot: ' + String.join(auditEntries, '; '));
    }
}