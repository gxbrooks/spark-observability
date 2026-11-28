(function executeRule(current, previous /*null when async*/) {
  // brooks-lab: an incident opened on a RabbitMQ queue gets a work note naming the queue's
  // publishers (with their recent publish counts) and consumers, so a backlog can be traced to the
  // workloads loading it (EvtMgmtCustomIncidentPopulator.queueTrafficNote).
  try {
    // The incident handler may link the alert after this async rule starts: take the alert linked
    // to this incident, else the queue's most recent alert of the last 30 minutes.
    var findAlert = function (byIncident) {
      var a = new GlideRecord('em_alert');
      a.addQuery('cmdb_ci', current.getValue('cmdb_ci'));
      if (byIncident) {
        a.addQuery('incident', current.getUniqueValue());
      } else {
        a.addQuery('sys_created_on', '>=', gs.minutesAgoStart(30));
      }
      a.orderByDesc('sys_created_on');
      a.setLimit(1);
      a.query();
      return a.next() ? a : null;
    };
    var alert = findAlert(true) || findAlert(false);
    var note = EvtMgmtCustomIncidentPopulator.queueTrafficNote(current.getValue('cmdb_ci'), alert);
    if (note) {
      current.work_notes = note;
      current.update();
    }
  } catch (e) {
    gs.error('incident-queue-traffic: ' + e);
  }
})(current, previous);
