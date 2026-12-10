// Netlify Function: send-email
// Called from portals to send transactional emails via SendGrid
// SENDGRID_API_KEY set in Netlify → Site settings → Environment variables

const TEMPLATES = {
  carer_invite: (d) => ({
    subject: 'Welcome to Gigi Care — your carer portal login',
    html: `<h2>Welcome to Gigi Care, ${d.carerName || 'there'}!</h2>
      <p>Your carer portal account is ready.</p>
      <p><b>Email:</b> ${d.email || ''}<br><b>Temporary password:</b> ${d.tempPassword || ''}</p>
      <p><a href="${d.portalUrl || 'https://gigicare.com.au/carer'}">Log in to the carer portal →</a></p>
      <p>Please change your password on first login.</p>
      <p style="color:#888;font-size:13px">Gigi Care Australia · Precious Solace Pty Ltd · ABN 28 691 586 099</p>`
  }),
  family_invite: (d) => ({
    subject: 'Welcome to Gigi Care — your family portal login',
    html: `<h2>Welcome to Gigi Care, ${d.familyName || 'there'}!</h2>
      <p>Your family portal account is ready.</p>
      <p><b>Email:</b> ${d.email || ''}<br><b>Temporary password:</b> ${d.tempPassword || ''}</p>
      <p><a href="${d.portalUrl || 'https://gigicare.com.au/family'}">Log in to the family portal →</a></p>
      <p>Please change your password on first login.</p>
      <p style="color:#888;font-size:13px">Gigi Care Australia · Precious Solace Pty Ltd · ABN 28 691 586 099</p>`
  }),
  timesheet_approved: (d) => ({
    subject: `Timesheet approved — ${d.period || 'recent period'}`,
    html: `<h2>Timesheet Approved</h2>
      <p>Hi ${d.carerName || 'there'},</p>
      <p>Your timesheet for <b>${d.period || 'the recent period'}</b> has been approved.</p>
      <p><b>Hours:</b> ${d.hours || '—'}<br><b>Rate:</b> $${d.rate || '—'}<br><b>Total:</b> $${d.total || '—'}</p>
      <p><a href="${d.portalUrl || 'https://gigicare.com.au/carer'}">View in the carer portal →</a></p>
      <p style="color:#888;font-size:13px">Gigi Care Australia · Precious Solace Pty Ltd</p>`
  }),
  timesheet_rejected: (d) => ({
    subject: `Timesheet needs revision — ${d.period || 'recent period'}`,
    html: `<h2>Timesheet Revision Needed</h2>
      <p>Hi ${d.carerName || 'there'},</p>
      <p>Your timesheet for <b>${d.period || 'the recent period'}</b> needs revision.</p>
      <p><b>Hours:</b> ${d.hours || '—'}<br><b>Rate:</b> $${d.rate || '—'}<br><b>Total:</b> $${d.total || '—'}</p>
      <p>Please log in to the carer portal to review and resubmit.</p>
      <p><a href="${d.portalUrl || 'https://gigicare.com.au/carer'}">Go to carer portal →</a></p>
      <p style="color:#888;font-size:13px">Gigi Care Australia · Precious Solace Pty Ltd</p>`
  }),
  service_request_actioned: (d) => ({
    subject: `Care request update — ${d.clientName || 'your loved one'}`,
    html: `<h2>Care Request Update</h2>
      <p>Hi ${d.familyName || 'there'},</p>
      <p>Your care request for <b>${d.clientName || 'your loved one'}</b> has been updated.</p>
      <p><b>Request:</b> ${d.request || '—'}<br><b>Status:</b> ${d.status || '—'}</p>
      ${d.adminNote ? `<p><b>Note from care team:</b> ${d.adminNote}</p>` : ''}
      <p><a href="${d.portalUrl || 'https://gigicare.com.au/family'}">View in the family portal →</a></p>
      <p style="color:#888;font-size:13px">Gigi Care Australia · Precious Solace Pty Ltd</p>`
  }),
  referral_submitted: (d) => ({
    subject: `Referral received — ${d.clientName || 'new client'}`,
    html: `<h2>Referral Received</h2>
      <p>Hi ${d.partnerName || 'there'},</p>
      <p>Your referral for <b>${d.clientName || 'the client'}</b> has been received.</p>
      <p><b>Service:</b> ${d.service || '—'}<br><b>Priority:</b> ${d.priority || 'Routine'}</p>
      <p>Our intake team will be in touch within the SLA for this priority level.</p>
      <p style="color:#888;font-size:13px">Gigi Care Australia · Precious Solace Pty Ltd · ABN 28 691 586 099</p>`
  })
};

exports.handler = async (event) => {
  // Handle CORS preflight
  if (event.httpMethod === 'OPTIONS') {
    return {
      statusCode: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type'
      },
      body: ''
    };
  }

  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, body: JSON.stringify({ error: 'Method not allowed' }) };
  }

  const SENDGRID_API_KEY = process.env.SENDGRID_API_KEY;
  if (!SENDGRID_API_KEY) {
    return { statusCode: 500, body: JSON.stringify({ error: 'Email service not configured' }) };
  }

  let body;
  try {
    body = JSON.parse(event.body);
  } catch {
    return { statusCode: 400, body: JSON.stringify({ error: 'Invalid JSON' }) };
  }

  const { type, to, data } = body;
  let { subject, html } = body;
  const emailBody = body.body;

  if (!to) {
    return { statusCode: 400, body: JSON.stringify({ error: 'Missing required field: to' }) };
  }

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) {
    return { statusCode: 400, body: JSON.stringify({ error: 'Invalid email address' }) };
  }

  // If type + data were sent (portal pattern), generate subject & html from template
  if (type && !subject && TEMPLATES[type]) {
    const tpl = TEMPLATES[type](data || {});
    subject = tpl.subject;
    html = tpl.html;
  }

  if (!subject) {
    subject = type ? 'Gigi Care — ' + type.replace(/_/g, ' ') : 'Message from Gigi Care';
  }

  if (!html && !emailBody && data) {
    html = Object.entries(data).map(([k, v]) => `<b>${k}</b>: ${v}`).join('<br>');
  }

  const senders = {
    carer_invite: { name: 'Gigi Care', email: 'hello@gigicare.com.au' },
    family_invite: { name: 'Gigi Care', email: 'hello@gigicare.com.au' },
    timesheet_approved: { name: 'Gigi Care Roster', email: 'hello@gigicare.com.au' },
    timesheet_rejected: { name: 'Gigi Care Roster', email: 'hello@gigicare.com.au' },
    service_request_actioned: { name: 'Gigi Care Family Portal', email: 'hello@gigicare.com.au' },
    referral_submitted: { name: 'Gigi Care Referrals', email: 'hello@gigicare.com.au' },
    invoice: { name: 'Gigi Care Billing', email: 'hello@gigicare.com.au' }
  };

  const sender = senders[type] || { name: 'Gigi Care', email: 'hello@gigicare.com.au' };

  const payload = {
    personalizations: [{ to: [{ email: to }] }],
    from: { email: sender.email, name: sender.name },
    subject: subject,
    content: html
      ? [{ type: 'text/html', value: html }]
      : [{ type: 'text/plain', value: emailBody || '' }]
  };

  try {
    const res = await fetch('https://api.sendgrid.com/v3/mail/send', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + SENDGRID_API_KEY,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify(payload)
    });

    if (res.status === 202) {
      return {
        statusCode: 200,
        headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' },
        body: JSON.stringify({ success: true })
      };
    }
    const errText = await res.text();
    console.error('SendGrid error:', res.status, errText);
    return { statusCode: 502, body: JSON.stringify({ error: 'Email delivery failed' }) };

  } catch (err) {
    console.error('send-email error:', err.message);
    return { statusCode: 500, body: JSON.stringify({ error: 'Internal error' }) };
  }
};
