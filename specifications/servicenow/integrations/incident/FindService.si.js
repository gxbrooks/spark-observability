/**
 * FindService — CI -> Service Instance / Dynamic CI Group -> Service Offering (BSO/TSO) -> Service,
 * with an alert-tag fallback when the CSDM graph comes up empty, writing the Incident's
 * service_offering and business_service as each hop resolves.
 *
 * Server-side (ES5, synchronous GlideRecord) implementation of findService.js (the design's
 * pseudocode). Same contract: no find*() method throws; each returns the record it found
 * (GlideRecord) or null, so the pipeline composes with plain `||`. The backbone, in
 * resolveServiceForAlert, is the pseudocode's expression:
 *
 *   var service = this.findService(alert, incident,
 *     this.findServiceOffering(alert, incident,
 *       this.findServiceInstance(alert, ci) || this.findDynamicCIGroup(alert, ci)));
 *
 * Differences from the pseudocode, for this instance's data model:
 *   - The Incident is not created here: the brooks-lab alert management rule creates it, and the
 *     business rule em-alert-find-service runs this pipeline the moment the alert gets its incident.
 *   - findServiceInstance also takes one "Depends on::Used by" hop to the CIs that consume the
 *     alert's CI (findConsumingServiceInstance), which is what carries a RabbitMQ queue alert to
 *     the business offering of the workload that drains the queue. Without it a queue resolves
 *     only through its Dynamic CI Group, to the technical offering of the broker.
 *   - findServiceInstance accepts only service instances linked to an offering (CSDM-modelled).
 *     Dynatrace-generated calculated services (cmdb_ci_service_calculated, e.g. "My web
 *     application") also hold infrastructure CIs in svc_ci_assoc but belong to no offering;
 *     taking one would end the pipeline at a dead end and hide the Dynamic CI Group path.
 *     Skipped candidates are logged.
 *   - Dynamic CI Groups hang off their Technical offering with Contains::Contained by (CSDM 5,
 *     as sn-sync creates them), service instances with Depends on::Used by; findServiceOffering
 *     accepts both.
 *   - A Technical offering is recognised by service_classification = "Technical Service" (this
 *     instance's field; there is no consumer_type).
 *   - The activity log is collected and written once, as one work note on the alert and on the
 *     incident, instead of one journal entry per line.
 *
 * Properties: brooks_lab.find_service.default_service_instance (name or sys_id; empty = none).
 * Alert tags (additional_info): snow_service_offering, snow_business_service (display names).
 * Representation: specifications/servicenow/integrations/incident/FindService.si.js
 */
var FindService = Class.create();
FindService.ALERT_TAG_KEYS = {
  serviceOffering: 'snow_service_offering',
  businessService: 'snow_business_service',
};
FindService.REL_TYPES = ['Depends on::Used by', 'Contains::Contained by'];
FindService.prototype = {
  initialize: function () {
    this.lines = [];
  },

  // ---------------------------------------------------------------------------
  // Activity log: every happy and sad path writes one line, naming the source of
  // the value (CSDM graph, alert tag, configured default).
  // ---------------------------------------------------------------------------
  logActivity: function (alert, level, stage, message) {
    this.lines.push('[' + stage + '] ' + String(level).toUpperCase() + ': ' + message);
  },

  flushActivityLog: function (alert, incident) {
    if (this.lines.length === 0) {
      return;
    }
    var note = 'find-service:\n' + this.lines.join('\n');
    this.lines = [];
    var targets = [['em_alert', alert], ['incident', incident]];
    for (var i = 0; i < targets.length; i++) {
      var rec = targets[i][1];
      if (!rec) {
        continue;
      }
      if (!this.isPersisted(rec)) {
        rec.work_notes = note; // saved with the incident insert
        continue;
      }
      var gr = new GlideRecord(targets[i][0]);
      if (gr.get(rec.getUniqueValue())) {
        gr.work_notes = note;
        gr.update();
      }
    }
  },

  /**
   * True when rec exists in the database. The incident handler hands the populator an initialized
   * incident whose isNewRecord() is false although it has not been inserted yet, so isNewRecord()
   * alone is not enough.
   */
  isPersisted: function (rec) {
    if (!rec || rec.isNewRecord()) {
      return false;
    }
    var probe = new GlideRecord(rec.getTableName());
    return probe.get(rec.getUniqueValue());
  },

  /**
   * A record for the work note: its name, as a link to the record. The name is the text a reader
   * needs, so it is the text; the sys_id is only the address, so it goes in the href. ServiceNow
   * renders HTML in a journal entry solely inside [code] tags, the same way its own alert and
   * event notes link records. The link is relative, so it opens on whichever instance reads it,
   * and it targets the record's own class table so the record opens on its proper form.
   */
  describe: function (gr) {
    if (!gr) {
      return 'none';
    }
    var sysId = gr.getUniqueValue();
    var name = gr.getDisplayValue() || sysId;
    return '[code]<a href="' + gr.getTableName() + '.do?sys_id=' + sysId + '">' +
      this.escapeHtml(name) + '</a>[/code]';
  },

  /** Record names reach the note inside an anchor, so the markup characters in them are escaped. */
  escapeHtml: function (text) {
    return String(text)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  },

  pickFirstAndLogIfAmbiguous: function (alert, stage, candidates, describe) {
    if (candidates.length > 1) {
      var names = [];
      for (var i = 0; i < candidates.length; i++) {
        names.push(describe(candidates[i]));
      }
      this.logActivity(
        alert, 'warn', stage,
        'Found ' + candidates.length + ' candidates (expected at most 1): ' + names.join(', ') +
        '. Using the first; this indicates a data-model integrity issue worth fixing upstream, ' +
        'not a legitimate tie to break silently.'
      );
    }
    return candidates[0];
  },

  /** The CI record in its own class (so instanceOf and class-specific fields work), or null. */
  getCi: function (sysId) {
    if (!sysId) {
      return null;
    }
    var base = new GlideRecord('cmdb_ci');
    if (!base.get(sysId)) {
      return null;
    }
    var gr = new GlideRecord(base.getValue('sys_class_name'));
    return gr.get(sysId) ? gr : null;
  },

  additionalInfo: function (alert) {
    try {
      return JSON.parse(alert.getValue('additional_info') || '{}') || {};
    } catch (e) {
      return {};
    }
  },

  relTypeIds: function () {
    if (this._relTypeIds) {
      return this._relTypeIds;
    }
    var ids = [];
    var rt = new GlideRecord('cmdb_rel_type');
    rt.addQuery('name', 'IN', FindService.REL_TYPES.join(','));
    rt.query();
    while (rt.next()) {
      ids.push(rt.getUniqueValue());
    }
    this._relTypeIds = ids;
    return ids;
  },

  /** The service_offering record with this sys_id, or null. */
  getOffering: function (sysId) {
    var gr = new GlideRecord('service_offering');
    return gr.get(sysId) ? gr : null;
  },

  /** Offering relationships (parent = service_offering, child = subject). */
  getOfferingRelationshipsFor: function (subjectSysId) {
    var rels = [];
    var rel = new GlideRecord('cmdb_rel_ci');
    rel.addQuery('child', subjectSysId);
    rel.addQuery('type', 'IN', this.relTypeIds().join(','));
    rel.addQuery('parent.sys_class_name', 'service_offering');
    rel.orderBy('sys_created_on');
    rel.query();
    while (rel.next()) {
      rels.push({ parent: rel.getValue('parent'), type: rel.type.getDisplayValue() });
    }
    return rels;
  },

  updateIncident: function (incident, fields) {
    if (!incident) {
      return;
    }
    if (!this.isPersisted(incident)) {
      // Called from the incident populator before insert: set the fields, the insert saves them.
      // Never update() here: update() on an unsaved record inserts it, and the incident handler
      // then inserts it again (two incidents with the same number).
      for (var k in fields) {
        if (fields.hasOwnProperty(k)) {
          incident.setValue(k, fields[k]);
        }
      }
      return;
    }
    var changed = false;
    for (var f in fields) {
      if (fields.hasOwnProperty(f) && incident.getValue(f) !== fields[f]) {
        incident.setValue(f, fields[f]);
        changed = true;
      }
    }
    if (changed) {
      incident.update();
    }
  },

  // ---------------------------------------------------------------------------
  // Alert-tag fallbacks (take only the alert).
  // ---------------------------------------------------------------------------
  findFallbackServiceOffering: function (alert) {
    var key = FindService.ALERT_TAG_KEYS.serviceOffering;
    var offeringName = this.additionalInfo(alert)[key];
    if (offeringName) {
      var offering = new GlideRecord('service_offering');
      if (offering.get('name', offeringName)) {
        this.logActivity(alert, 'warn', 'serviceOffering',
          'Resolved offering ' + this.describe(offering) + " from the '" + key +
          "' alert tag value '" + offeringName + "'.");
        return offering;
      } else {
        this.logActivity(alert, 'warn', 'serviceOffering',
          "'" + key + "' alert tag value '" + offeringName + "' did not match any Service Offering by name.");
        return null;
      }
    } else {
      this.logActivity(alert, 'info', 'serviceOffering',
        "No '" + key + "' tag present on the alert to fall back to.");
      return null;
    }
  },

  findFallbackService: function (alert) {
    var key = FindService.ALERT_TAG_KEYS.businessService;
    var serviceName = this.additionalInfo(alert)[key];
    if (serviceName) {
      var service = new GlideRecord('cmdb_ci_service');
      service.addQuery('name', serviceName);
      service.addQuery('sys_class_name', '!=', 'service_offering');
      service.setLimit(1);
      service.query();
      if (service.next()) {
        this.logActivity(alert, 'warn', 'service',
          'Resolved Business Service ' + this.describe(service) + " from the '" + key +
          "' alert tag value '" + serviceName + "'.");
        return service;
      } else {
        this.logActivity(alert, 'warn', 'service',
          "'" + key + "' alert tag value '" + serviceName + "' did not match any Business Service by name.");
        return null;
      }
    } else {
      this.logActivity(alert, 'info', 'service',
        "No '" + key + "' tag present on the alert to fall back to.");
      return null;
    }
  },

  // ---------------------------------------------------------------------------
  // Dynamic CI Group membership lookup only (svc_ci_assoc, service is a DCG).
  // ---------------------------------------------------------------------------
  findDynamicCIGroup: function (alert, ci) {
    if (!ci) {
      this.logActivity(alert, 'warn', 'dynamicCiGroup', 'Alert has no CI to check Dynamic CI Group membership for.');
      return null;
    } else {
      var groups = [];
      var assoc = new GlideRecord('svc_ci_assoc');
      assoc.addQuery('ci_id', ci.getUniqueValue());
      assoc.addQuery('service_id.sys_class_name', 'cmdb_ci_query_based_service');
      assoc.query();
      while (assoc.next()) {
        var g = this.getCi(assoc.getValue('service_id'));
        if (g) {
          groups.push(g);
        }
      }
      if (groups.length === 0) {
        this.logActivity(alert, 'info', 'dynamicCiGroup',
          'CI ' + this.describe(ci) + ' is not a member of any Dynamic CI Group.');
        return null;
      } else {
        var self = this;
        var group = this.pickFirstAndLogIfAmbiguous(alert, 'dynamicCiGroup', groups,
          function (x) { return self.describe(x); });
        this.logActivity(alert, 'info', 'dynamicCiGroup',
          'CI ' + this.describe(ci) + ' is a member of Dynamic CI Group ' + this.describe(group) + '.');
        return group;
      }
    }
  },

  // ---------------------------------------------------------------------------
  // findServiceInstance(alert, ci)
  //   1. svc_ci_assoc membership (ci_id = ci) in a service instance linked to an offering
  //   2. CI is itself a service instance (cmdb_ci_service_auto, not a Dynamic CI Group)
  //      AND that instance is linked to an offering -- otherwise it is not an answer
  //   3. resolution patterns, in order (see the TPG, "Mapping CIs to service instances"):
  //        a. queue consumer       -- findConsumingServiceInstance
  //        b. workload controller  -- findControllerServiceInstance
  //   4. the configured default service instance, or null
  // ---------------------------------------------------------------------------
  findServiceInstance: function (alert, ci) {
    if (!ci) {
      this.logActivity(alert, 'warn', 'serviceInstance', 'Alert has no CI to resolve a service instance from.');
      return null;
    } else {
      var held = this.modelledServiceInstancesHolding(ci.getUniqueValue());
      var linked = held.linked;
      var unlinked = held.unlinked;
      if (unlinked.length > 0) {
        var names = [];
        for (var i = 0; i < unlinked.length; i++) {
          names.push(this.describe(unlinked[i]));
        }
        this.logActivity(alert, 'info', 'serviceInstance',
          'Ignored ' + unlinked.length + ' service(s) holding CI ' + this.describe(ci) +
          ' that belong to no offering (not CSDM-modelled): ' + names.join(', ') + '.');
      }

      if (linked.length > 0) {
        var self = this;
        var serviceInstance = this.pickFirstAndLogIfAmbiguous(alert, 'serviceInstance', linked,
          function (x) { return self.describe(x); });
        this.logActivity(alert, 'info', 'serviceInstance',
          'Resolved CI ' + this.describe(ci) + ' to service instance ' + this.describe(serviceInstance) +
          ' via svc_ci_assoc.');
        return serviceInstance;
      } else {
        var isInstanceItself = ci.instanceOf('cmdb_ci_service_auto') && !ci.instanceOf('cmdb_ci_query_based_service');
        // Being a service instance is only an answer when the record is CSDM-modelled. A
        // connector-created calculated service is a cmdb_ci_service_auto descendant and holds
        // itself as its own member, so without the offering check this branch returned the CI,
        // the offering lookup then failed, and the resolution patterns below never ran.
        var modelledItself = isInstanceItself &&
          this.getOfferingRelationshipsFor(ci.getUniqueValue()).length > 0;
        if (modelledItself) {
          this.logActivity(alert, 'info', 'serviceInstance',
            'CI ' + this.describe(ci) + ' is itself a service instance with an offering; using it directly.');
          return ci;
        } else {
          if (isInstanceItself) {
            this.logActivity(alert, 'info', 'serviceInstance',
              'CI ' + this.describe(ci) + ' is itself a service instance but belongs to no offering, ' +
              'so it is not an answer on its own; trying the resolution patterns.');
          }
          var consumerInstance = this.findConsumingServiceInstance(alert, ci);
          if (consumerInstance) {
            return consumerInstance;
          }
          var controllerInstance = this.findControllerServiceInstance(alert, ci);
          if (controllerInstance) {
            return controllerInstance;
          }
          var defaultInstance = this.getDefaultServiceInstance();
          if (defaultInstance) {
            this.logActivity(alert, 'warn', 'serviceInstance',
              'CI ' + this.describe(ci) + ' has no svc_ci_assoc membership in a modelled service instance, ' +
              'is not itself a service instance, and neither the consumer nor the controller pattern '+
              'resolved it; using the configured ' +
              'default service instance ' + this.describe(defaultInstance) + ' instead. This is a CSDM ' +
              'coverage gap worth closing, not a transient miss.');
          } else {
            this.logActivity(alert, 'info', 'serviceInstance',
              'CI ' + this.describe(ci) + ' has no svc_ci_assoc membership in a modelled service instance, ' +
              'is not itself a service instance, no resolution pattern applied, and no default service instance ' +
              'is configured either.');
          }
          return defaultInstance; // may be null: a valid, final answer here.
        }
      }
    }
  },

  /**
   * Service instances that hold ciSysId as a member (svc_ci_assoc), split by whether an offering
   * relates to them. Dynamic CI Groups are left out: findDynamicCIGroup is the separate branch.
   */
  modelledServiceInstancesHolding: function (ciSysId) {
    var linked = [];
    var unlinked = [];
    var seen = {};
    var assoc = new GlideRecord('svc_ci_assoc');
    assoc.addQuery('ci_id', ciSysId);
    assoc.addQuery('service_id.sys_class_name', '!=', 'cmdb_ci_query_based_service');
    assoc.query();
    while (assoc.next()) {
      var sid = assoc.getValue('service_id');
      if (seen[sid]) {
        continue;
      }
      seen[sid] = true;
      var svc = this.getCi(sid);
      if (!svc) {
        continue;
      }
      (this.getOfferingRelationshipsFor(sid).length > 0 ? linked : unlinked).push(svc);
    }
    return { linked: linked, unlinked: unlinked };
  },

  // ---------------------------------------------------------------------------
  // findConsumingServiceInstance(alert, ci): one "Depends on::Used by" hop from the CI to the CIs
  // that depend on it, and from there to a CSDM-modelled service instance.
  //
  // This is what gives a shared-infrastructure alert a *business* offering. A RabbitMQ queue CI is
  // a member of the technical Dynamic CI Group "RabbitMQ Queues (brooks-lab)" and of nothing else,
  // so without this hop every queue incident lands on the technical offering RabbitMQ - Production.
  // Its consumer, however, is a Deployment CI that tag-based Service Mapping has already put into
  // an application service instance, and a Business Service Offering depends on that instance. The
  // hop therefore answers "which business capability is this queue part of" — Ordering ->
  // ordering-api -> eShop Ordering API -> eShop Ordering - Production -> eShop Ordering — where the
  // Dynamic CI Group answers the different question "who runs the broker".
  //
  // RabbitMQ discovery writes the consumer edge as parent = consumer workload, child = queue
  // (playbooks/servicenow/discovery/rabbitmq/), the same direction Service Mapping uses for an
  // application's own dependencies. Publishers are a different relationship type
  // ("Receives data from::Sends data to", parent = queue) and are deliberately not followed: the
  // workload that drains a queue owns its backlog, and a queue typically has many publishers but
  // one consumer. Service-class parents are skipped so the hop never walks into an offering.
  //
  // The business offering wins over the technical one while the lab runs one service offering per
  // incident; logAlternateTechnicalPath records the technical offering that was passed over, which
  // is the input to the later multiple-offerings work.
  // ---------------------------------------------------------------------------
  findConsumingServiceInstance: function (alert, ci) {
    var consumers = [];
    var seen = {};
    var rel = new GlideRecord('cmdb_rel_ci');
    rel.addQuery('child', ci.getUniqueValue());
    rel.addQuery('type.name', 'Depends on::Used by');
    rel.orderBy('sys_created_on');
    rel.query();
    while (rel.next()) {
      var pid = rel.getValue('parent');
      if (seen[pid]) {
        continue;
      }
      seen[pid] = true;
      var consumer = this.getCi(pid);
      if (!consumer || consumer.instanceOf('cmdb_ci_service')) {
        continue;
      }
      consumers.push(consumer);
    }
    if (consumers.length === 0) {
      this.logActivity(alert, 'info', 'consumingServiceInstance',
        'No CI depends on ' + this.describe(ci) + " ('Depends on::Used by'), so there is no consuming " +
        'service instance to resolve it through.');
      return null;
    }

    var self = this;
    var candidates = [];
    for (var i = 0; i < consumers.length; i++) {
      var instances = this.modelledServiceInstancesHolding(consumers[i].getUniqueValue()).linked;
      for (var j = 0; j < instances.length; j++) {
        candidates.push({ consumer: consumers[i], instance: instances[j] });
      }
    }
    if (candidates.length === 0) {
      var consumerNames = [];
      for (var k = 0; k < consumers.length; k++) {
        consumerNames.push(this.describe(consumers[k]));
      }
      this.logActivity(alert, 'info', 'consumingServiceInstance',
        'The CIs that depend on ' + this.describe(ci) + ' belong to no modelled service instance ' +
        'either: ' + consumerNames.join(', ') + '.');
      return null;
    }

    var chosen = this.pickFirstAndLogIfAmbiguous(alert, 'consumingServiceInstance', candidates,
      function (c) { return self.describe(c.consumer) + ' -> ' + self.describe(c.instance); });
    this.logActivity(alert, 'info', 'consumingServiceInstance',
      'Resolved CI ' + this.describe(ci) + ' to service instance ' + this.describe(chosen.instance) +
      ' through its consumer ' + this.describe(chosen.consumer) + " ('Depends on::Used by').");
    this.logAlternateTechnicalPath(alert, ci);
    return chosen.instance;
  },

  // ---------------------------------------------------------------------------
  // findControllerServiceInstance(alert, ci): the workload-controller resolution pattern.
  //
  // Two typed hops, "Runs on::Runs" then "Instantiates::Instantiated by", from a CI that cannot
  // carry a service-instance tag to the one that does. It is what gives a Dynatrace calculated
  // service a business offering: the SaaS connector creates one CI per detected endpoint --
  // "spark-application (/) - SERVICE-2677B2BEED580C1A", "Ordering.API - SERVICE-..." -- relates it
  // to the runtime CI it was observed on, and relates it to nothing else. 84 of this instance's
  // 101 connector-created calculated services carry that edge.
  //
  //   calculated service  -Runs on::Runs->  pod  -Instantiated by->  controller  -member of->  SI
  //
  // Why the controller and not the node: the pattern must be functional in the direction it is
  // followed (TPG Statement 4.2.10). A pod has exactly one controller, so that hop answers; a node
  // runs every pod scheduled to it, so from a node the traversal reaches many services and answers
  // nothing. The node belongs to a technology management offering instead.
  //
  // Hop 1 can return more than one runtime CI when a detected service spans several pods. Those
  // pods normally share a controller, so the composition is functional after the controllers are
  // deduplicated; when it is not, pickFirstAndLogIfAmbiguous records every candidate in the work
  // note rather than choosing silently.
  //
  // Service-class CIs are skipped on both hops so the pattern never walks into an offering.
  // ---------------------------------------------------------------------------
  findControllerServiceInstance: function (alert, ci) {
    var runtimeCis = this.relatedCis(ci.getUniqueValue(), 'Runs on::Runs', 'child');
    if (runtimeCis.length === 0) {
      this.logActivity(alert, 'info', 'controllerServiceInstance',
        this.describe(ci) + " runs on nothing ('Runs on::Runs'), so the controller pattern does not apply.");
      return null;
    }

    var self = this;
    var controllers = [];
    var seenController = {};
    for (var i = 0; i < runtimeCis.length; i++) {
      var owners = this.relatedCis(runtimeCis[i].getUniqueValue(), 'Instantiates::Instantiated by', 'parent');
      for (var j = 0; j < owners.length; j++) {
        var cid = owners[j].getUniqueValue();
        if (seenController[cid]) {
          continue;
        }
        seenController[cid] = true;
        controllers.push({ runtime: runtimeCis[i], controller: owners[j] });
      }
    }
    if (controllers.length === 0) {
      var runtimeNames = [];
      for (var r = 0; r < runtimeCis.length; r++) {
        runtimeNames.push(this.describe(runtimeCis[r]));
      }
      this.logActivity(alert, 'info', 'controllerServiceInstance',
        this.describe(ci) + ' runs on ' + runtimeNames.join(', ') +
        ", and nothing instantiates those, so the controller pattern does not apply.");
      return null;
    }

    var candidates = [];
    for (var c = 0; c < controllers.length; c++) {
      var instances = this.modelledServiceInstancesHolding(controllers[c].controller.getUniqueValue()).linked;
      for (var k = 0; k < instances.length; k++) {
        candidates.push({
          runtime: controllers[c].runtime,
          controller: controllers[c].controller,
          instance: instances[k]
        });
      }
    }
    if (candidates.length === 0) {
      var controllerNames = [];
      for (var n = 0; n < controllers.length; n++) {
        controllerNames.push(this.describe(controllers[n].controller));
      }
      this.logActivity(alert, 'info', 'controllerServiceInstance',
        'The controllers behind ' + this.describe(ci) + ' belong to no modelled service instance ' +
        'either: ' + controllerNames.join(', ') + '.');
      return null;
    }

    var chosen = this.pickFirstAndLogIfAmbiguous(alert, 'controllerServiceInstance', candidates,
      function (x) {
        return self.describe(x.runtime) + ' -> ' + self.describe(x.controller) + ' -> ' + self.describe(x.instance);
      });
    this.logActivity(alert, 'info', 'controllerServiceInstance',
      'Resolved CI ' + this.describe(ci) + ' to service instance ' + this.describe(chosen.instance) +
      ' through ' + this.describe(chosen.runtime) + " ('Runs on::Runs') and its controller " +
      this.describe(chosen.controller) + " ('Instantiated by').");
    this.logAlternateTechnicalPath(alert, ci);
    return chosen.instance;
  },

  /**
   * CIs related to ciSysId by one relationship type, in one direction. `want` names the side of
   * cmdb_rel_ci to return: 'child' queries parent = ciSysId, 'parent' queries child = ciSysId.
   * Service-class CIs are dropped so a traversal never walks into an offering. Ordered by
   * creation so the choice is stable between runs.
   */
  relatedCis: function (ciSysId, typeName, want) {
    var out = [];
    var seen = {};
    var rel = new GlideRecord('cmdb_rel_ci');
    rel.addQuery(want === 'child' ? 'parent' : 'child', ciSysId);
    rel.addQuery('type.name', typeName);
    rel.orderBy('sys_created_on');
    rel.query();
    while (rel.next()) {
      var otherId = rel.getValue(want);
      if (!otherId || seen[otherId]) {
        continue;
      }
      seen[otherId] = true;
      var other = this.getCi(otherId);
      if (!other || other.instanceOf('cmdb_ci_service')) {
        continue;
      }
      out.push(other);
    }
    return out;
  },

  /**
   * Record, without using it, the Dynamic CI Group and technical offering the CI would have
   * resolved to. Written when a business offering was reached another way, so the work note shows
   * both owners of the failed component.
   */
  logAlternateTechnicalPath: function (alert, ci) {
    var assoc = new GlideRecord('svc_ci_assoc');
    assoc.addQuery('ci_id', ci.getUniqueValue());
    assoc.addQuery('service_id.sys_class_name', 'cmdb_ci_query_based_service');
    assoc.query();
    while (assoc.next()) {
      var group = this.getCi(assoc.getValue('service_id'));
      if (!group) {
        continue;
      }
      var rels = this.getOfferingRelationshipsFor(group.getUniqueValue());
      for (var i = 0; i < rels.length; i++) {
        var offering = this.getOffering(rels[i].parent);
        if (offering) {
          this.logActivity(alert, 'info', 'serviceOffering',
            'Not used, recorded for the multiple-offerings case: ' + this.describe(ci) +
            ' is also a member of Dynamic CI Group ' + this.describe(group) + ', whose technical ' +
            'offering is ' + this.describe(offering) + '.');
        }
      }
    }
  },

  getDefaultServiceInstance: function () {
    var ref = String(gs.getProperty('brooks_lab.find_service.default_service_instance', '') || '');
    if (!ref) {
      return null;
    }
    var gr = new GlideRecord('cmdb_ci_service_auto');
    if (gr.get(ref) || gr.get('name', ref)) {
      return this.getCi(gr.getUniqueValue());
    }
    return null;
  },

  // ---------------------------------------------------------------------------
  // CSDM 5 check: a Dynamic CI Group should relate only to a Technical offering.
  // ---------------------------------------------------------------------------
  warnIfDynamicCIGroupOfferingNotTechnical: function (alert, subject, offering) {
    var subjectIsDynamicCIGroup = subject.instanceOf('cmdb_ci_query_based_service');
    if (subjectIsDynamicCIGroup) {
      var isTechnicalOffering = String(offering.getValue('service_classification')) === 'Technical Service';
      if (isTechnicalOffering) {
        // Correctly a Technical offering: nothing to warn about.
      } else {
        this.logActivity(alert, 'warn', 'serviceOffering',
          'DCG_RELATED_TO_BSO_NOT_TSO: Dynamic CI Group ' + this.describe(subject) + ' is related to offering ' +
          this.describe(offering) + ', which is not a Technical Service offering. Per CSDM 5 a Dynamic CI ' +
          'Group should relate only to a technical offering; a data-quality issue on the relationship. ' +
          'The resolution itself still succeeded with this offering.');
      }
    } else {
      // Subject is a service instance: this check does not apply.
    }
  },

  // ---------------------------------------------------------------------------
  // findServiceOffering(alert, incident, subject): sets incident.service_offering.
  // ---------------------------------------------------------------------------
  findServiceOffering: function (alert, incident, subject) {
    if (!subject) {
      this.logActivity(alert, 'warn', 'serviceOffering',
        'No service instance or Dynamic CI Group was found for this CI; trying the alert-tag fallback directly.');
      var fallbackOffering = this.findFallbackServiceOffering(alert);
      if (fallbackOffering) {
        this.updateIncident(incident, { service_offering: fallbackOffering.getUniqueValue() });
        return fallbackOffering;
      } else {
        this.logActivity(alert, 'error', 'serviceOffering',
          'No subject was available for this alert, and the alert-tag fallback did not resolve a Service Offering either.');
        return null;
      }
    } else {
      var rels = this.getOfferingRelationshipsFor(subject.getUniqueValue());
      if (rels.length > 0) {
        var self = this;
        var rel = this.pickFirstAndLogIfAmbiguous(alert, 'serviceOffering', rels,
          function (r) { return self.describe(self.getOffering(r.parent)); });
        var offering = this.getOffering(rel.parent);
        this.logActivity(alert, 'info', 'serviceOffering',
          'Resolved ' + this.describe(subject) + ' to offering ' + this.describe(offering) +
          ' via the CSDM graph (' + rel.type + ').');
        this.warnIfDynamicCIGroupOfferingNotTechnical(alert, subject, offering);
        this.updateIncident(incident, { service_offering: offering.getUniqueValue() });
        return offering;
      } else {
        this.logActivity(alert, 'warn', 'serviceOffering',
          this.describe(subject) + ' has no BSO/TSO relationship via the CSDM graph; trying the alert-tag fallback.');
        var fallback = this.findFallbackServiceOffering(alert);
        if (fallback) {
          this.warnIfDynamicCIGroupOfferingNotTechnical(alert, subject, fallback);
          this.updateIncident(incident, { service_offering: fallback.getUniqueValue() });
          return fallback;
        } else {
          this.logActivity(alert, 'error', 'serviceOffering',
            this.describe(subject) + ' has no BSO/TSO relationship via the CSDM graph, and the alert-tag ' +
            'fallback did not resolve a Service Offering either.');
          return null;
        }
      }
    }
  },

  // ---------------------------------------------------------------------------
  // findService(alert, incident, serviceOffering): sets incident.business_service from the
  // offering's native parent field (a Business Service, or a Technology Management Service).
  // ---------------------------------------------------------------------------
  findService: function (alert, incident, serviceOffering) {
    if (!serviceOffering) {
      this.logActivity(alert, 'warn', 'service', 'No Service Offering was found; trying the alert-tag fallback directly.');
      var fallbackService = this.findFallbackService(alert);
      if (fallbackService) {
        this.updateIncident(incident, { business_service: fallbackService.getUniqueValue() });
        return fallbackService;
      } else {
        this.logActivity(alert, 'error', 'service',
          'No Service Offering was available for this alert, and the alert-tag fallback did not resolve a Business Service either.');
        return null;
      }
    } else {
      var parentSysId = serviceOffering.getValue('parent');
      if (parentSysId) {
        var service = this.getCi(parentSysId);
        this.logActivity(alert, 'info', 'service',
          'Resolved offering ' + this.describe(serviceOffering) + ' to service ' + this.describe(service) +
          ' via its parent field.');
        this.updateIncident(incident, { business_service: parentSysId });
        return service;
      } else {
        this.logActivity(alert, 'warn', 'service',
          'Offering ' + this.describe(serviceOffering) + ' has no parent service set; trying the alert-tag fallback.');
        var fallback = this.findFallbackService(alert);
        if (fallback) {
          this.updateIncident(incident, { business_service: fallback.getUniqueValue() });
          return fallback;
        } else {
          this.logActivity(alert, 'error', 'service',
            'Offering ' + this.describe(serviceOffering) + ' has no parent service set, and the alert-tag ' +
            'fallback did not resolve a Business Service either.');
          return null;
        }
      }
    }
  },

  /** The alert's CI (em_alert has one cmdb_ci), or null. */
  selectPrincipalCiForAlert: function (alert) {
    var ci = alert.cmdb_ci.nil() ? null : this.getCi(alert.getValue('cmdb_ci'));
    if (!ci) {
      this.logActivity(alert, 'warn', 'input', 'Alert has no associated CI at all.');
    }
    return ci;
  },

  /**
   * Main entry point: the alert and the incident the alert management rule created for it.
   * Returns { incident, service } (service may be null).
   */
  resolveServiceForAlert: function (alert, incident) {
    var ci = this.selectPrincipalCiForAlert(alert); // may be null

    var service = this.findService(alert, incident,
      this.findServiceOffering(alert, incident,
        this.findServiceInstance(alert, ci) || this.findDynamicCIGroup(alert, ci)));

    this.flushActivityLog(alert, incident);
    return { incident: incident, service: service };
  },

  type: 'FindService',
};
