var EvtMgmtCustomIncidentPopulator = Class.create();
EvtMgmtCustomIncidentPopulator.prototype = {
  initialize: function () {},
  type: 'EvtMgmtCustomIncidentPopulator',
};

/**
 * Called by EvtMgmtIncidentHandler (Create incident from Alert / createIncident).
 * L2I: incident.cmdb_ci = service instance; correlate by SI + sn-log-signature.
 * All SGO-Dynatrace alerts: sn-impact / sn-urgency drive SN priority.
 * Non-L2I alerts still create incidents (CPU / K8s); SI is set when resolvable.
 *
 * @return true to continue incident insert; false to abort (correlated / no SI).
 */
EvtMgmtCustomIncidentPopulator.populateFieldsFromAlert = function (
  alert,
  task,
  rule
) {
  try {
    if (!alert || !task) {
      return true;
    }

    var resolver = new ResolveApplicationService();
    var isL2i = resolver.isL2iCriticalLogAlert(alert);

    if (!isL2i) {
      resolver.applySnPriorityToTask(alert, task, false);
      var siOther = resolver.resolveServiceInstanceForIncident(alert);
      if (siOther && siOther.sysId) {
        task.cmdb_ci = siOther.sysId;
      }
      EvtMgmtCustomIncidentPopulator.resolveService(alert, task);
      return true;
    }

    var corr = alert.correlation_group
      ? alert.correlation_group.toString()
      : '';
    if (corr === 'Secondary') {
      return false;
    }

    var si = resolver.resolveServiceInstanceForIncident(alert);
    if (!si || !si.sysId) {
      gs.info(
        'EvtMgmtCustomIncidentPopulator: abort L2I — no service instance on ' +
          alert.number
      );
      return false;
    }

    var classLine =
      si.classLine || resolver.extractLogSignature(alert) || '';
    var shortDesc = resolver.buildCriticalLogIncidentShortDescription(
      classLine
    );

    var openInc = new GlideRecord('incident');
    openInc.addQuery('cmdb_ci', si.sysId);
    openInc.addQuery('active', true);
    // Resolved (6) incidents stay active=true until Closed: never join them.
    openInc.addQuery('state', '<', 6);
    openInc.addQuery('short_description', shortDesc);
    openInc.setLimit(1);
    openInc.query();
    if (openInc.next()) {
      alert.incident = openInc.sys_id;
      resolver.applySnPriorityToTask(alert, openInc, true);
      openInc.work_notes =
        'Correlated alert ' +
        alert.number +
        ' via EvtMgmtCustomIncidentPopulator (' +
        si.how +
        '); sn-impact=' +
        (openInc.impact || '') +
        ' sn-urgency=' +
        (openInc.urgency || '');
      openInc.update();
      // The alert joins an incident that may predate service resolution (or was opened without a
      // CSDM home): resolve its service offering and service now. The em-alert-find-service BR
      // does not see this link (the handler saves the alert without running business rules).
      try {
        new FindService().resolveServiceForAlert(alert, openInc);
      } catch (eFs) {
        gs.error('EvtMgmtCustomIncidentPopulator: FindService on join: ' + eFs);
      }
      gs.info(
        'EvtMgmtCustomIncidentPopulator: linked ' +
          alert.number +
          ' → ' +
          openInc.number
      );
      return false;
    }

    task.cmdb_ci = si.sysId;
    task.short_description = shortDesc;
    resolver.applySnPriorityToTask(alert, task, false);
    if (task.isValidField('description') && alert.description) {
      var d = alert.description.toString();
      if (d.length > 4000) {
        d = d.substring(0, 3980) + '\n...[truncated]';
      }
      task.description = d;
    }
    gs.info(
      'EvtMgmtCustomIncidentPopulator: L2I CI=' +
        si.sysId +
        ' short=' +
        shortDesc +
        ' impact=' +
        (task.impact || '') +
        ' urgency=' +
        (task.urgency || '') +
        ' via ' +
        si.how
    );
    EvtMgmtCustomIncidentPopulator.resolveService(alert, task);
    return true;
  } catch (e) {
    gs.error(
      'EvtMgmtCustomIncidentPopulator.populateFieldsFromAlert: ' + e
    );
    return true;
  }
};

/**
 * Fill the new incident's service_offering and business_service before it is inserted
 * (FindService works on the unsaved task). The em-alert-find-service BR cannot be relied on for
 * this: the incident handler links the alert to its incident without running business rules.
 */
EvtMgmtCustomIncidentPopulator.resolveService = function (alert, task) {
  try {
    new FindService().resolveServiceForAlert(alert, task);
  } catch (e) {
    gs.error('EvtMgmtCustomIncidentPopulator.resolveService: ' + e);
  }
};

/**
 * Queue traffic note for an incident on a RabbitMQ queue: who feeds and who drains the queue, so a
 * backlog can be traced to the workloads loading it. Called by the incident-queue-traffic business
 * rule (async, after insert); the incident handler rewrites the description after the populator, so
 * the note goes to work_notes instead.
 *   - publishers: CMDB "Receives data from::Sends data to" children of the queue (RabbitMQ discovery,
 *     from Dynatrace producer spans resolved through the broker's bindings);
 *   - consumers: CMDB "Depends on::Used by" parents of the queue (RabbitMQ discovery, live consumers);
 *   - publish counts of the last 30 minutes per publisher and routing key, from the Dynatrace
 *     workflow's queue_publishers step (alert additional_info queue_publishers_json), narrowed to the
 *     queue's publishers.
 *     Only routing keys bound to the queue count (cmdb_key_value rabbitmq.binding/<exchange>/<key>,
 *     written by RabbitMQ discovery).
 * @param queueId sys_id of the cmdb_ci_appl_rabbitmq_queue
 * @param alert   em_alert GlideRecord (may be null: no counts then)
 * @return note text, or '' when queueId is not a queue
 */
EvtMgmtCustomIncidentPopulator.queueTrafficNote = function (queueId, alert) {
  try {
    var queue = new GlideRecord('cmdb_ci_appl_rabbitmq_queue');
    if (!queueId || !queue.get(queueId)) {
      return '';
    }
    var related = function (field, otherField, typeName) {
      var names = [];
      var rel = new GlideRecord('cmdb_rel_ci');
      rel.addQuery(field, queueId);
      rel.addQuery('type.name', typeName);
      rel.query();
      while (rel.next()) {
        names.push(rel[otherField].name.toString());
      }
      return names.sort();
    };
    var publishers = related('parent', 'child', 'Receives data from::Sends data to');
    var consumers = related('child', 'parent', 'Depends on::Used by');

    var rows = [];
    if (alert) {
      try {
        var info = JSON.parse(alert.additional_info.toString() || '{}');
        var raw = info.queue_publishers_json;
        rows = typeof raw === 'string' ? JSON.parse(raw) : raw || [];
      } catch (eRows) {
        rows = [];
      }
    }
    // Bindings recorded by RabbitMQ discovery: rabbitmq.binding/<exchange>/<routing key>. Count only
    // publishes routed to this queue; without recorded bindings, count all of a publisher's publishes.
    var bound = {};
    var nBound = 0;
    var kv = new GlideRecord('cmdb_key_value');
    kv.addQuery('configuration_item', queueId);
    kv.addQuery('key', 'STARTSWITH', 'rabbitmq.binding/');
    kv.query();
    while (kv.next()) {
      bound[kv.key.toString().substring('rabbitmq.binding/'.length)] = true;
      nBound++;
    }
    var counts = {};
    var order = [];
    for (var i = 0; i < rows.length; i++) {
      var r = rows[i];
      if (publishers.indexOf(r.workload) < 0) {
        continue;
      }
      if (nBound && !bound[r.exchange + '/' + r.routing_key]) {
        continue;
      }
      if (!counts[r.workload]) {
        counts[r.workload] = { total: 0, keys: [] };
        order.push(r.workload);
      }
      counts[r.workload].total += parseInt(r.publishes, 10) || 0;
      counts[r.workload].keys.push(r.routing_key + ' ' + r.publishes);
    }

    var lines = ['Queue traffic: ' + queue.name];
    lines.push(
      'Publishers (CMDB, from Dynatrace traces): ' +
        (publishers.length ? publishers.join(', ') : 'none recorded')
    );
    for (var j = 0; j < order.length; j++) {
      var w = order[j];
      lines.push('  ' + w + ': ' + counts[w].total + ' publishes in the last 30 min (' + counts[w].keys.join('; ') + ')');
    }
    if (rows.length && !order.length) {
      lines.push('  None of these published to this queue in the last 30 min.');
    }
    if (rows.length && !nBound) {
      lines.push('  (Counts are all of each publisher\'s publishes: no bindings recorded on the queue CI.)');
    }
    if (!rows.length) {
      lines.push('  (No publish counts: the alert carries no queue_publishers_json.)');
    }
    lines.push(
      'Consumers (CMDB, from the broker): ' +
        (consumers.length ? consumers.join(', ') : 'none — the queue has no consumer')
    );
    return lines.join('\n');
  } catch (e) {
    gs.error('EvtMgmtCustomIncidentPopulator.queueTrafficNote: ' + e);
    return '';
  }
};
