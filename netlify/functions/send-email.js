// Netlify Function: send-email
// Sends transactional emails via Resend (resend.com)
// RESEND_API_KEY set in Netlify → Site settings → Environment variables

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

const SENDERS = {
  carer_invite:            'Gigi Care <hello@gigicare.com.au>',
  family_invite:           'Gigi Care <hello@gigicare.com.au>',
  timesheet_approved:      'Gigi Care Roster <hello@gigicare.com.au>',
  timesheet_rejected:      'Gigi Care Roster <hello@gigicare.com.au>',
  service_request_actioned:'Gigi Care Family Portal <hello@gigicare.com.au>',
  referral_submitted:      'Gigi Care Referrals <hello@gigicare.com.au>',
  invoice:                 'Gigi Care Billing <hello@gigicare.com.au>'
};

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type'
};

// Simple in-memory rate limiter (resets on function cold start)
const rateLimits = {};
function checkRateLimit(ip, maxPerMinute) {
  const now = Date.now();
  const key = ip || 'unknown';
  if (!rateLimits[key]) rateLimits[key] = [];
  rateLimits[key] = rateLimits[key].filter(t => now - t < 60000);
  if (rateLimits[key].length >= maxPerMinute) return false;
  rateLimits[key].push(now);
  return true;
}

exports.handler = async (event) => {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: CORS, body: '' };
  }

  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, body: JSON.stringify({ error: 'Method not allowed' }) };
  }

  const clientIp = (event.headers && (event.headers['x-forwarded-for'] || event.headers['client-ip'])) || 'unknown';
  if (!checkRateLimit(clientIp, 10)) {
    return { statusCode: 429, headers: CORS, body: JSON.stringify({ error: 'Too many requests. Please try again in a minute.' }) };
  }

  const RESEND_API_KEY = process.env.RESEND_API_KEY;
  if (!RESEND_API_KEY) {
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

  if (type && !subject && TEMPLATES[type]) {
    const tpl = TEMPLATES[type](data || {});
    subject = tpl.subject;
    html = tpl.html;
  }

  if (!subject) {
    subject = type ? 'Gigi Care — ' + type.replace(/_/g, ' ') : 'Message from Gigi Care';
  }

  if (!html && !emailBody && data) {
    html = Object.entries(data).map(([k, v]) => '<b>' + k + '</b>: ' + v).join('<br>');
  }

  const from = SENDERS[type] || 'Gigi Care <hello@gigicare.com.au>';

  const payload = {
    from: from,
    to: [to],
    subject: subject,
    html: html || emailBody || ''
  };

  try {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + RESEND_API_KEY,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify(payload)
    });

    if (res.ok) {
      return {
        statusCode: 200,
        headers: Object.assign({ 'Content-Type': 'application/json' }, CORS),
        body: JSON.stringify({ success: true })
      };
    }

    const errText = await res.text();
    console.error('Resend error:', res.status, errText);
    return { statusCode: 502, body: JSON.stringify({ error: 'Email delivery failed' }) };

  } catch (err) {
    console.error('send-email error:', err.message);
    return { statusCode: 500, body: JSON.stringify({ error: 'Internal error' }) };
  }
};
