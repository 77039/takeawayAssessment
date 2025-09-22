global class PartProductSyncBatch implements Database.Batchable<SObject>, Database.Stateful {
    global PartProductSyncBatch() { }

    global Database.QueryLocator start(Database.BatchableContext bc) {
        if (!PartProductSyncUtil.isUserAuthorized()) {
            // only authorized users may execute
            throw new PartProductSyncUtil.AuthorizationException('User is not authorized to run Part-Product synchronization.');
        }

        String q = 'SELECT Id, Name, Part_Number__c, Active__c, Product__c FROM SQX_Part__c ' +
                   'WHERE Active__c = true AND Product__c = NULL';
        return Database.getQueryLocator(q);
    }

    global void execute(Database.BatchableContext bc, List<SQX_Part__c> scope) {
        if (scope == null || scope.isEmpty()) return;

        // Build maps keyed by "Name|PartNumber" (normalized)
        Map<String, List<SQX_Part__c>> partsByKey = new Map<String, List<SQX_Part__c>>();
        Set<String> partNumbers = new Set<String>();

        for (SQX_Part__c p : scope) {
            String nameVal = (p.Name == null) ? '' : p.Name.trim();
            String pn = (p.Part_Number__c == null) ? '' : p.Part_Number__c.trim();
            String key = nameVal + '|' + pn;
            if (!partsByKey.containsKey(key)) partsByKey.put(key, new List<SQX_Part__c>());
            partsByKey.get(key).add(p);
            if (!String.isBlank(pn)) partNumbers.add(pn);
        }

        // Query existing Product2 records by product code (partNumber)
        Map<String, Product2> existingProdByKey = new Map<String, Product2>();
        if (!partNumbers.isEmpty()) {
            // Fetch products whose ProductCode matches any part number in this batch
            for (Product2 prod : [SELECT Id, Name, ProductCode FROM Product2 WHERE ProductCode IN :partNumbers]) {
                String k = (prod.Name == null ? '' : prod.Name.trim()) + '|' + (prod.ProductCode == null ? '' : prod.ProductCode.trim());
                if (!existingProdByKey.containsKey(k)) existingProdByKey.put(k, prod);
            }
        }

        // Prepare new products to create (one per unique key missing from existingProdByKey)
        List<Product2> productsToInsert = new List<Product2>();
        List<String> newKeysOrder = new List<String>(); // preserve order to map results back by index
        for (String key : partsByKey.keySet()) {
            if (!existingProdByKey.containsKey(key)) {
                // create a new Product2 record based on mapping
                String[] parts = key.split('\\|', 2);
                String nm = (parts.size() > 0) ? parts[0] : '';
                String code = (parts.size() > 1) ? parts[1] : '';
                Product2 p = new Product2(
                    Name = nm,
                    ProductCode = code,
                    IsActive = true
                );
                productsToInsert.add(p);
                newKeysOrder.add(key);
            }
        }

        // Insert new products (bulk, non-blocking)
        Map<String, Id> insertedProductIdByKey = new Map<String, Id>();
        if (!productsToInsert.isEmpty()) {
            Database.SaveResult[] results = Database.insert(productsToInsert, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    insertedProductIdByKey.put(newKeysOrder[i], productsToInsert[i].Id);
                } else {
                    // log insert error (System.debug here; replace with proper logging if needed)
                    for (Database.Error err : results[i].getErrors()) {
                        System.debug('Product insert error for key ' + newKeysOrder[i] + ': ' + err.getStatusCode() + ' - ' + err.getMessage());
                    }
                }
            }
        }

        // Map products (existing + newly inserted) back to parts and update parts list
        List<SQX_Part__c> partsToUpdate = new List<SQX_Part__c>();
        for (String key : partsByKey.keySet()) {
            Id productId = null;
            if (existingProdByKey.containsKey(key)) {
                productId = existingProdByKey.get(key).Id;
            } else if (insertedProductIdByKey.containsKey(key)) {
                productId = insertedProductIdByKey.get(key);
            }
            if (productId != null) {
                for (SQX_Part__c pr : partsByKey.get(key)) {
                    pr.Product__c = productId;
                    partsToUpdate.add(pr);
                }
            }
        }

        // Update parts (non-blocking)
        if (!partsToUpdate.isEmpty()) {
            Database.SaveResult[] updateResults = Database.update(partsToUpdate, false);
            for (Integer i=0; i < updateResults.size(); i++) {
                if (!updateResults[i].isSuccess()) {
                    // log update errors
                    // 
                    for (Database.Error err : updateResults[i].getErrors()) {
                        System.debug('Part update error for Id ' + partsToUpdate[i].Id + ': ' + err.getStatusCode() + ' - ' + err.getMessage());
                    }
                }
            }
        }
    }

    global void finish(Database.BatchableContext bc) {
        // Optionally: notify admins / log summary / create custom Sync Log records.
        System.debug('PartProductSyncBatch finished at ' + Datetime.now());
    }
}