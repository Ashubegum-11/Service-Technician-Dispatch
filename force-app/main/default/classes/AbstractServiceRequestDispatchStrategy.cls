public abstract class AbstractServiceRequestDispatchStrategy implements IServiceRequestDispatchStrategy {
    public abstract Map<Id, Id> selectTechnicians(List<Service_Request__c> requests);

    protected Map<Id, List<Technician_Skill__c>> findEligibleTechnicians(
        List<Service_Request__c> requests
    ) {
        Map<Id, List<Technician_Skill__c>> candidatesByRequestId =
            new Map<Id, List<Technician_Skill__c>>();
        Map<Id, String> categoryByRequestId = new Map<Id, String>();
        Set<String> categories = new Set<String>();

        if (requests == null || requests.isEmpty()) {
            return candidatesByRequestId;
        }

        for (Service_Request__c request : requests) {
            if (request == null || request.Id == null) {
                continue;
            }

            candidatesByRequestId.put(
                request.Id,
                new List<Technician_Skill__c>()
            );

            if (String.isBlank(request.Service_Category__c)) {
                continue;
            }

            String categoryKey = request.Service_Category__c.trim().toLowerCase();
            categoryByRequestId.put(request.Id, categoryKey);
            categories.add(categoryKey);
        }

        if (categories.isEmpty()) {
            return candidatesByRequestId;
        }

        Map<String, Set<Id>> activeSkillIdsByName = new Map<String, Set<Id>>();
        Set<Id> activeSkillIds = new Set<Id>();

        for (Skill__c skill : [
            SELECT Id, Name
            FROM Skill__c
            WHERE Active__c = true AND Name IN :categories
        ]) {
            String skillNameKey = skill.Name.trim().toLowerCase();
            if (!activeSkillIdsByName.containsKey(skillNameKey)) {
                activeSkillIdsByName.put(skillNameKey, new Set<Id>());
            }
            activeSkillIdsByName.get(skillNameKey).add(skill.Id);
            activeSkillIds.add(skill.Id);
        }

        if (activeSkillIds.isEmpty()) {
            return candidatesByRequestId;
        }

        Map<Id, List<Technician_Skill__c>> assignmentsBySkillId =
            new Map<Id, List<Technician_Skill__c>>();

        for (Technician_Skill__c assignment : [
            SELECT Id, Technician__c, Skill__c, Skill_Level__c
            FROM Technician_Skill__c
            WHERE Skill__c IN :activeSkillIds
                AND Technician__r.Availability_Status__c = 'Available'
        ]) {
            if (!assignmentsBySkillId.containsKey(assignment.Skill__c)) {
                assignmentsBySkillId.put(
                    assignment.Skill__c,
                    new List<Technician_Skill__c>()
                );
            }
            assignmentsBySkillId.get(assignment.Skill__c).add(assignment);
        }

        for (Id requestId : categoryByRequestId.keySet()) {
            List<Technician_Skill__c> requestCandidates =
                new List<Technician_Skill__c>();
            Set<Id> matchingSkillIds = activeSkillIdsByName.get(
                categoryByRequestId.get(requestId)
            );

            if (matchingSkillIds != null) {
                for (Id skillId : matchingSkillIds) {
                    if (assignmentsBySkillId.containsKey(skillId)) {
                        requestCandidates.addAll(assignmentsBySkillId.get(skillId));
                    }
                }
            }

            candidatesByRequestId.put(requestId, requestCandidates);
        }

        return candidatesByRequestId;
    }
}