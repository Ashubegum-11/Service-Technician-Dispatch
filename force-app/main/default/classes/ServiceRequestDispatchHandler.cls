public class ServiceRequestDispatchHandler {
    @TestVisible
    private static Boolean isExecuting = false;

    @TestVisible
    private static Boolean dispatchEnabledOverride;

    private static Boolean isDispatchEnabled() {
        if (dispatchEnabledOverride != null) {
            return dispatchEnabledOverride;
        }

        Dispatch_Control__mdt control =
            Dispatch_Control__mdt.getInstance('Global_Dispatch_Control');

        return control != null && control.Dispatch_Enabled__c;
    }

    private static void enqueueDispatchAudit(Set<Id> requestIds) {
        if (requestIds == null || requestIds.isEmpty()) {
            return;
        }
        // Never let the audit job break dispatch: skip it when already asynchronous or at the queueable limit.
        if (System.isQueueable() || System.isBatch() || System.isFuture() ||
            Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            return;
        }
        try {
            System.enqueueJob(new DispatchAuditQueueable(requestIds));
        } catch (Exception queueError) {
            System.debug(LoggingLevel.WARN, 'Dispatch audit could not be queued: ' + queueError.getMessage());
        }
    }

    public static void handleAfterInsert(List<Service_Request__c> newRequests) {
        if (isExecuting) {
            return;
        }
        if (newRequests == null || newRequests.isEmpty()) {
            return;
        }

        isExecuting = true;
        try {
            if (!isDispatchEnabled()) {
                return;
            }

            Map<String, List<Service_Request__c>> requestsByPriority =
                new Map<String, List<Service_Request__c>>();
            Map<Id, Service_Request__c> requestsById = new Map<Id, Service_Request__c>();
            for (Service_Request__c requestRecord : newRequests) {
                if (requestRecord == null ||
                    requestRecord.Id == null ||
                    requestRecord.Request_Status__c != 'New') {
                    continue;
                }
                String priorityKey = String.isBlank(requestRecord.Priority__c)
                    ? ''
                    : requestRecord.Priority__c;
                if (!requestsByPriority.containsKey(priorityKey)) {
                    requestsByPriority.put(priorityKey, new List<Service_Request__c>());
                }
                requestsByPriority.get(priorityKey).add(requestRecord);
                requestsById.put(requestRecord.Id, requestRecord);
            }
            if (requestsByPriority.isEmpty()) {
                return;
            }
            Map<Id, Id> technicianByRequestId = new Map<Id, Id>();
            for (String priorityKey : requestsByPriority.keySet()) {
                IServiceRequestDispatchStrategy strategy = DispatchSelector.getStrategy(priorityKey);
                Map<Id, Id> selectedTechnicians =
                    strategy.selectTechnicians(requestsByPriority.get(priorityKey));
                if (selectedTechnicians == null) {
                    continue;
                }
                for (Id requestId : selectedTechnicians.keySet()) {
                    Id technicianId = selectedTechnicians.get(requestId);
                    if (requestsById.containsKey(requestId) && technicianId != null) {
                        technicianByRequestId.put(requestId, technicianId);
                    }
                }
            }
            if (technicianByRequestId.isEmpty()) {
                return;
            }
            List<Job_Assignment__c> assignments = new List<Job_Assignment__c>();
            DateTime assignedAt = DateTime.newInstance(
                Date.today(),
                Time.newInstance(0, 0, 0, 0)
            );
            for (Id requestId : technicianByRequestId.keySet()) {
                Service_Request__c requestRecord = requestsById.get(requestId);
                String requestName = String.isBlank(requestRecord.Name)
                    ? String.valueOf(requestId)
                    : requestRecord.Name;
                String assignmentName = 'Auto Dispatch - ' + requestName;
                if (assignmentName.length() > 80) {
                    assignmentName = assignmentName.substring(0, 80);
                }
                assignments.add(new Job_Assignment__c(
                    Name = assignmentName,
                    Service_Request__c = requestId,
                    Technician__c = technicianByRequestId.get(requestId),
                    Assignment_Status__c = 'Assigned',
                    Assigned_On__c = assignedAt
                ));
            }
            insert assignments;
            enqueueDispatchAudit(new Set<Id>(technicianByRequestId.keySet()));
        } catch (DispatchSelector.DispatchSelectorException dispatchError) {
        for (Service_Request__c requestRecord : newRequests) {
            if (requestRecord != null) {
                requestRecord.addError(
                    'Automatic dispatch is unavailable because its strategy configuration is invalid. Contact your Salesforce administrator.'
                );
            }
        }
        } finally {
            isExecuting = false;
        }
    }
}