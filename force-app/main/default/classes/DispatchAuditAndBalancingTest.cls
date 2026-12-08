@IsTest(SeeAllData=false)
private class DispatchAuditAndBalancingTest {
    private static Integer serialNumber = 0;

    @testSetup
    static void setupCustomer() {
        insert HomeEaseTestDataFactory.newCustomer('Balance');
    }

    private static String uniqueToken() {
        serialNumber++;
        return String.valueOf(DateTime.now().getTime()) + '_' + String.valueOf(serialNumber);
    }

    private static String activePicklistValue(Schema.DescribeFieldResult fieldDescribe) {
        for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        System.assert(false, 'Expected an active picklist value for ' + fieldDescribe.getName());
        return null;
    }

    private static Customer__c balanceCustomer() {
        return [SELECT Id FROM Customer__c LIMIT 1];
    }

    private static Technician__c createTechnician() {
        Technician__c technician = HomeEaseTestDataFactory.newTechnician(uniqueToken(), 'Available');
        Database.insert(technician, AccessLevel.SYSTEM_MODE);
        return technician;
    }

    private static Skill__c createActiveSkill(String category) {
        Skill__c skill = HomeEaseTestDataFactory.newActiveSkill(category);
        insert skill;
        return skill;
    }

    private static void linkTechnician(Id technicianId, Id skillId, String skillLevel) {
        insert HomeEaseTestDataFactory.newTechnicianSkill(technicianId, skillId, skillLevel);
    }

    private static List<Service_Request__c> newRequests(Id customerId, String category, String priority, Integer total) {
        List<Service_Request__c> requests = new List<Service_Request__c>();
        for (Integer i = 0; i < total; i++) {
            requests.add(HomeEaseTestDataFactory.newRequest(
                customerId, category, priority, 'New', 'Balance request ' + i
            ));
        }
        return requests;
    }

    @IsTest
    static void auditJobIsQueuedWhenRequestsAreDispatched() {
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Skill__c skill = createActiveSkill(category);
        Technician__c technician = createTechnician();
        linkTechnician(technician.Id, skill.Id, 'Intermediate');

        Test.startTest();
        insert newRequests(balanceCustomer().Id, category, 'Low', 1);
        Integer queuedJobs = Limits.getQueueableJobs();
        Test.stopTest();

        System.assertEquals(1, queuedJobs, 'A dispatched request should queue exactly one dispatch audit job.');
        System.assertEquals(
            1,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Technician__c = :technician.Id],
            'The request should still be assigned to the only eligible technician.'
        );
    }

    @IsTest
    static void noAuditJobWhenNothingIsDispatched() {
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);

        Test.startTest();
        insert newRequests(balanceCustomer().Id, category, 'Low', 1);
        Integer queuedJobs = Limits.getQueueableJobs();
        Test.stopTest();

        System.assertEquals(0, queuedJobs, 'No audit job should be queued when no technician is selected.');
        System.assertEquals(0, [SELECT COUNT() FROM Job_Assignment__c], 'No assignment should exist without an eligible technician.');
    }

    @IsTest
    static void standardDispatchSpreadsOneBatchAcrossTechnicians() {
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Skill__c skill = createActiveSkill(category);
        Technician__c first = createTechnician();
        Technician__c second = createTechnician();
        linkTechnician(first.Id, skill.Id, 'Intermediate');
        linkTechnician(second.Id, skill.Id, 'Intermediate');

        Test.startTest();
        insert newRequests(balanceCustomer().Id, category, 'Low', 4);
        Test.stopTest();

        System.assertEquals(
            2,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Technician__c = :first.Id],
            'Four requests in one batch should give the first technician two assignments.'
        );
        System.assertEquals(
            2,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Technician__c = :second.Id],
            'Four requests in one batch should give the second technician two assignments.'
        );
    }

    @IsTest
    static void urgentDispatchSpreadsEqualSkillTechniciansInOneBatch() {
        String category = activePicklistValue(Schema.SObjectType.Service_Request__c.fields.Service_Category__c);
        Skill__c skill = createActiveSkill(category);
        Technician__c first = createTechnician();
        Technician__c second = createTechnician();
        linkTechnician(first.Id, skill.Id, 'Advanced');
        linkTechnician(second.Id, skill.Id, 'Advanced');

        Test.startTest();
        insert newRequests(balanceCustomer().Id, category, 'Urgent', 4);
        Test.stopTest();

        System.assertEquals(
            2,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Technician__c = :first.Id],
            'Equal-skill technicians should share four urgent requests, two each (first technician).'
        );
        System.assertEquals(
            2,
            [SELECT COUNT() FROM Job_Assignment__c WHERE Technician__c = :second.Id],
            'Equal-skill technicians should share four urgent requests, two each (second technician).'
        );
    }
}
