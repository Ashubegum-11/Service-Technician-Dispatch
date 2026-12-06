trigger ServiceRequestTrigger on Service_Request__c (after insert) {
    ServiceRequestDispatchHandler.handleAfterInsert(Trigger.new);
}