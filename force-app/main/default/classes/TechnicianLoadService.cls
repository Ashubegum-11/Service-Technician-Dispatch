public class TechnicianLoadService {
    public static Map<Id, Integer> getOpenAssignmentCounts(Set<Id> technicianIds) {
        Map<Id, Integer> countsByTechnicianId = new Map<Id, Integer>();

        if (technicianIds == null || technicianIds.isEmpty()) {
            return countsByTechnicianId;
        }

        for (AggregateResult result : [
            SELECT Technician__c technicianId, COUNT(Id) assignmentCount
            FROM Job_Assignment__c
            WHERE Technician__c IN :technicianIds
                AND Assignment_Status__c IN (
                    'Proposed',
                    'Assigned',
                    'Accepted',
                    'In Progress'
                )
            GROUP BY Technician__c
        ]) {
            countsByTechnicianId.put(
                (Id) result.get('technicianId'),
                (Integer) result.get('assignmentCount')
            );
        }

        for (Id technicianId : technicianIds) {
            if (technicianId != null && !countsByTechnicianId.containsKey(technicianId)) {
                countsByTechnicianId.put(technicianId, 0);
            }
        }

        return countsByTechnicianId;
    }
}