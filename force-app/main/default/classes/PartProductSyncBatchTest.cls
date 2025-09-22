@isTest
private class PartProductSyncBatchTest {
    // helper to create user with profile name
    private static User createUserWithProfile(String profileName, String usernamePrefix) {
        Profile p = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1];
        User u = new User(
            Username = usernamePrefix + '.' + String.valueOf(Math.abs(Crypto.getRandomInteger())) + '@testorg.com',
            Email = usernamePrefix + '@testorg.com',
            Alias = usernamePrefix.substring(0, Math.min(8, usernamePrefix.length())),
            TimeZoneSidKey = 'GMT',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            LastName = 'TestUser',
            ProfileId = p.Id
        );
        insert u;
        return u;
    }

    static testMethod void testExistingProductIsLinked() {
        User admin = createUserWithProfile('System Administrator', 'adminuser1');

        Product2 prod = new Product2(Name='Part A', ProductCode='PA-001', IsActive=true);
        insert prod;

        SQX_Part__c part = new SQX_Part__c(Name='Part A', Part_Number__c='PA-001', Active__c=true);
        insert part;

        System.runAs(admin) {
            Test.startTest();
            Database.executeBatch(new PartProductSyncBatch(), 200);
            Test.stopTest();
        }

        part = [SELECT Id, Product__c FROM SQX_Part__c WHERE Id = :part.Id];
        System.assertNotEquals(null, part.Product__c, 'Part should be linked to product');
        System.assertEquals(prod.Id, part.Product__c, 'Part should link to the existing product');
    }

    static testMethod void testProductCreationAndLinking() {
        User admin = createUserWithProfile('System Administrator', 'adminuser2');

        // No product with this code/name exists
        SQX_Part__c part = new SQX_Part__c(Name='Part B', Part_Number__c='PB-001', Active__c=true);
        insert part;

        System.runAs(admin) {
            Test.startTest();
            Database.executeBatch(new PartProductSyncBatch(), 200);
            Test.stopTest();
        }

        part = [SELECT Id, Product__c FROM SQX_Part__c WHERE Id = :part.Id];
        System.assertNotEquals(null, part.Product__c, 'Part should have been linked to newly created product');

        Product2 created = [SELECT Id, Name, ProductCode, IsActive FROM Product2 WHERE Id = :part.Product__c];
        System.assertEquals('Part B', created.Name);
        System.assertEquals('PB-001', created.ProductCode);
        System.assertEquals(true, created.IsActive);
    }

    static testMethod void testInactivePartSkipped() {
        User admin = createUserWithProfile('System Administrator', 'adminuser3');

        SQX_Part__c inactivePart = new SQX_Part__c(Name='Part C', Part_Number__c='PC-001', Active__c=false);
        insert inactivePart;

        System.runAs(admin) {
            Test.startTest();
            Database.executeBatch(new PartProductSyncBatch(), 200);
            Test.stopTest();
        }

        inactivePart = [SELECT Id, Product__c FROM SQX_Part__c WHERE Id = :inactivePart.Id];
        System.assertEquals(null, inactivePart.Product__c, 'Inactive part should not be processed');
    }

    static testMethod void testUnauthorizedUserCannotRun() {
        // Create standard user (not sys admin, assume profile 'Standard User' exists)
        User standardUser = createUserWithProfile('Standard User', 'stduser1');

        SQX_Part__c p = new SQX_Part__c(Name='Part D', Part_Number__c='PD-001', Active__c=true);
        insert p;

        Boolean threw = false;
        System.runAs(standardUser) {
            Test.startTest();
            try {
                Database.executeBatch(new PartProductSyncBatch(), 200);
            } catch (Exception ex) {
                threw = true;
                System.debug('Expected exception: ' + ex.getMessage());
            }
            Test.stopTest();
        }
        System.assertEquals(true, threw, 'Unauthorized user should not be allowed to run the job');
    }
}