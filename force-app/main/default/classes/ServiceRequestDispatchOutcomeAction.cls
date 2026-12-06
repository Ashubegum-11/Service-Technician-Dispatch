public with sharing class ServiceRequestDispatchOutcomeAction {
    public class OutcomeRequest {
        @InvocableVariable(label='Service Request ID' description='ID of the Service Request whose existing dispatch outcome should be read.' required=true)
        public Id serviceRequestId;
    }
    public class OutcomeResult {
        @InvocableVariable(label='Service Request ID' description='Service Request ID supplied for this result.') public Id serviceRequestId;
        @InvocableVariable(label='Visible Assignment Count' description='Number of related Job Assignments visible to the running user.') public Integer visibleAssignmentCount;
        @InvocableVariable(label='Assignment Found' description='Whether at least one related Job Assignment is visible to the running user.') public Boolean assignmentFound;
        @InvocableVariable(label='Assignment Status' description='Status, populated only when exactly one assignment is visible and the field is readable.') public String assignmentStatus;
        @InvocableVariable(label='Technician Name' description='Technician name, populated only when exactly one assignment is visible and the field is readable.') public String technicianName;
        @InvocableVariable(label='Assigned On' description='Assignment timestamp, populated only when exactly one assignment is visible and the field is readable.') public DateTime assignedOn;
        @InvocableVariable(label='Result Code' description='Machine-readable outcome code.') public String resultCode;
        @InvocableVariable(label='Message' description='Safe user-facing outcome message.') public String message;
    }
    @InvocableMethod(label='Get Service Request Dispatch Outcome' description='Reads visible Job Assignments for existing Service Requests. This action never runs dispatch or changes records.')
    public static List<OutcomeResult> getOutcome(List<OutcomeRequest> requests) {
        List<OutcomeResult> results = new List<OutcomeResult>();
        if (requests == null || requests.isEmpty()) return results;
        Set<Id> requestIds = new Set<Id>();
        String prefix = Service_Request__c.SObjectType.getDescribe().getKeyPrefix();
        for (OutcomeRequest row : requests) {
            if (row == null || row.serviceRequestId == null) {
                results.add(newOutcome(null, 0, false, null, null, null, 'INVALID_INPUT', 'Provide a Service Request ID to read dispatch details.'));
            } else if (prefix == null || !String.valueOf(row.serviceRequestId).startsWith(prefix)) {
                results.add(newOutcome(null, 0, false, null, null, null, 'INVALID_ID', 'The supplied ID is not a Service Request ID.'));
            } else {
                requestIds.add(row.serviceRequestId);
                results.add(null);
            }
        }
        if (requestIds.isEmpty()) return results;
        Map<Id, OutcomeResult> outcomes = new Map<Id, OutcomeResult>();
        Set<Id> visibleIds = new Set<Id>();
        try {
            for (Service_Request__c requestRecord : [
                SELECT Id FROM Service_Request__c WHERE Id IN :requestIds WITH USER_MODE
            ]) visibleIds.add(requestRecord.Id);
        } catch (QueryException accessError) {
            for (Id requestId : requestIds) outcomes.put(requestId, accessUnavailable(requestId));
            return alignResults(requests, results, outcomes);
        }
        for (Id requestId : requestIds) {
            if (!visibleIds.contains(requestId)) outcomes.put(requestId, newOutcome(requestId, 0, false, null, null, null, 'REQUEST_NOT_ACCESSIBLE', 'The Service Request is unavailable or not accessible to you.'));
        }
        if (visibleIds.isEmpty()) return alignResults(requests, results, outcomes);
        Map<Id, Integer> counts = new Map<Id, Integer>();
        try {
            for (AggregateResult summaryRow : [
                SELECT Service_Request__c requestId, COUNT(Id) visibleCount
                FROM Job_Assignment__c
                WHERE Service_Request__c IN :visibleIds
                WITH USER_MODE
                GROUP BY Service_Request__c
            ]) counts.put((Id)summaryRow.get('requestId'), (Integer)summaryRow.get('visibleCount'));
        } catch (QueryException accessError) {
            for (Id requestId : visibleIds) outcomes.put(requestId, accessUnavailable(requestId));
            return alignResults(requests, results, outcomes);
        }
        Set<Id> singleIds = new Set<Id>();
        for (Id requestId : visibleIds) {
            Integer countValue = counts.get(requestId);
            if (countValue == null) countValue = 0;
            if (countValue == 0) {
                outcomes.put(requestId, newOutcome(requestId, 0, false, null, null, null, 'NO_VISIBLE_ASSIGNMENT', 'No related Job Assignment is visible to you right now. This read-only check did not retry dispatch.'));
            } else if (countValue > 1) {
                outcomes.put(requestId, newOutcome(requestId, countValue, true, null, null, null, 'MULTIPLE_VISIBLE_ASSIGNMENTS', String.valueOf(countValue) + ' related Job Assignments are visible. Individual details are not shown because multiple assignments exist.'));
            } else {
                singleIds.add(requestId);
                outcomes.put(requestId, newOutcome(requestId, 1, true, null, null, null, 'ACCESS_UNAVAILABLE', 'Assignment details are temporarily unavailable.'));
            }
        }
        if (!singleIds.isEmpty()) {
            try {
                Map<Id, Job_Assignment__c> assignmentByRequest = new Map<Id, Job_Assignment__c>();
                for (Job_Assignment__c assignment : [
                    SELECT Service_Request__c, Assignment_Status__c, Technician__r.Name, Assigned_On__c
                    FROM Job_Assignment__c
                    WHERE Service_Request__c IN :singleIds
                    WITH USER_MODE
                ]) assignmentByRequest.put(assignment.Service_Request__c, assignment);
                for (Id requestId : singleIds) {
                    Job_Assignment__c assignment = assignmentByRequest.get(requestId);
                    if (assignment == null) {
                        outcomes.put(requestId, accessUnavailable(requestId));
                    } else {
                        outcomes.put(requestId, newOutcome(requestId, 1, true, assignment.Assignment_Status__c,
                            assignment.Technician__r == null ? null : assignment.Technician__r.Name,
                            assignment.Assigned_On__c, 'ASSIGNMENT_FOUND', 'One related Job Assignment is visible.'));
                    }
                }
            } catch (QueryException accessError) {
                for (Id requestId : singleIds) outcomes.put(requestId, accessUnavailable(requestId));
            }
        }
        return alignResults(requests, results, outcomes);
    }

    private static List<OutcomeResult> alignResults(List<OutcomeRequest> requests, List<OutcomeResult> results, Map<Id, OutcomeResult> outcomes) {
        for (Integer i = 0; i < requests.size(); i++) {
            if (results[i] == null) results[i] = copyOutcome(outcomes.get(requests[i].serviceRequestId));
        }
        return results;
    }

    private static OutcomeResult accessUnavailable(Id requestId) {
        return newOutcome(requestId, 0, false, null, null, null, 'ACCESS_UNAVAILABLE',
            'Assignment details are temporarily unavailable. No inaccessible record or technician details are shown.');
    }

    private static OutcomeResult newOutcome(Id requestId, Integer countValue, Boolean found, String statusValue,
        String technicianValue, DateTime assignedValue, String codeValue, String messageValue) {
        OutcomeResult result = new OutcomeResult();
        result.serviceRequestId = requestId;
        result.visibleAssignmentCount = countValue;
        result.assignmentFound = found;
        result.assignmentStatus = statusValue;
        result.technicianName = technicianValue;
        result.assignedOn = assignedValue;
        result.resultCode = codeValue;
        result.message = messageValue;
        return result;
    }

    private static OutcomeResult copyOutcome(OutcomeResult source) {
        if (source == null) return accessUnavailable(null);
        return newOutcome(source.serviceRequestId, source.visibleAssignmentCount, source.assignmentFound,
            source.assignmentStatus, source.technicianName, source.assignedOn, source.resultCode, source.message);
    }
}
