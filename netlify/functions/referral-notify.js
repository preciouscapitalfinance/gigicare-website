// Netlify Function: referral-notify
// Emails admin team when a new referral is submitted from the referral portal
// RESEND_API_KEY and ADMIN_NOTIFICATION_EMAIL set in Netlify env vars

const notifyRateLimits = {};
function checkNotifyRateLimit(ip) {
  const now = Date.now();
  const key = ip || 'unknown';
  if (!notifyRateLimits[key]) notifyRateLimits[key] = [];
  notifyRateLimits[key] = notifyRateLimits[key].filter(t => now - t < 60000);
  if (notifyRateLimits[key].length >= 10) return false;
  notifyRateLimits[key].push(now);
  return true;
}

function esc(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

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

  const clientIp = (event.headers && (event.headers['x-forwarded-for'] || event.headers['client-ip'])) || 'unknown';
  if (!checkNotifyRateLimit(clientIp)) {
    return { statusCode: 429, headers: { 'Access-Control-Allow-Origin': '*', 'Retry-After': '60' }, body: JSON.stringify({ error: 'Too many requests — try again in a minute' }) };
  }

  const RESEND_API_KEY = process.env.RESEND_API_KEY;
  const ADMIN_EMAIL = process.env.ADMIN_NOTIFICATION_EMAIL || 'hello@gigicare.com.au';

  if (!RESEND_API_KEY) {
    return { statusCode: 500, body: JSON.stringify({ error: 'Email service not configured' }) };
  }

  let body;
  try {
    body = JSON.parse(event.body);
  } catch {
    return { statusCode: 400, body: JSON.stringify({ error: 'Invalid JSON' }) };
  }

  const {
    clientName, dob, phone, address, fundingType,
    presentingNeed, servicesRequested, urgency,
    referrerName, referrerOrg, referrerPhone, referrerEmail
  } = body;

  if (!clientName || !referrerName || !urgency) {
    return { statusCode: 400, body: JSON.stringify({ error: 'Missing required referral fields' }) };
  }

  const urgencyColors = { Urgent: '#dc3545', Priority: '#fd7e14', Routine: '#28a745' };
  const urgencyColor = urgencyColors[urgency] || '#6c757d';

  const html = [
    '<div style="font-family:sans-serif;max-width:600px;margin:0 auto;border:1px solid #ddd;border-radius:8px;overflow:hidden">',
    '<div style="background:#3f1d3d;padding:24px;color:#fff">',
    '<h1 style="margin:0;font-size:22px">New Referral Received</h1>',
    '<span style="display:inline-block;margin-top:8px;padding:4px 12px;background:' + urgencyColor + ';border-radius:12px;font-size:12px;font-weight:bold">' + urgency.toUpperCase() + '</span>',
    '</div>',
    '<div style="padding:24px">',
    '<h2 style="color:#3f1d3d;border-bottom:2px solid #b8955a;padding-bottom:8px">Client Details</h2>',
    '<table style="width:100%;font-size:14px;border-collapse:collapse">',
    '<tr><td style="padding:6px 0;color:#666;width:140px">Name</td><td style="padding:6px 0;font-weight:bold">' + esc(clientName) + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Date of Birth</td><td style="padding:6px 0">' + esc(dob || 'Not provided') + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Phone</td><td style="padding:6px 0">' + esc(phone || 'Not provided') + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Address</td><td style="padding:6px 0">' + esc(address || 'Not provided') + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Funding Type</td><td style="padding:6px 0">' + esc(fundingType || 'Unknown') + '</td></tr>',
    '</table>',
    '<h2 style="color:#3f1d3d;border-bottom:2px solid #b8955a;padding-bottom:8px;margin-top:20px">Presenting Need</h2>',
    '<p style="font-size:14px;line-height:1.6">' + esc(presentingNeed || 'Not provided') + '</p>',
    '<h2 style="color:#3f1d3d;border-bottom:2px solid #b8955a;padding-bottom:8px;margin-top:20px">Services Requested</h2>',
    '<p style="font-size:14px">' + (Array.isArray(servicesRequested) ? servicesRequested.map(esc).join(', ') : esc(servicesRequested || 'Not specified')) + '</p>',
    '<h2 style="color:#3f1d3d;border-bottom:2px solid #b8955a;padding-bottom:8px;margin-top:20px">Referrer Details</h2>',
    '<table style="width:100%;font-size:14px;border-collapse:collapse">',
    '<tr><td style="padding:6px 0;color:#666;width:140px">Name</td><td style="padding:6px 0;font-weight:bold">' + esc(referrerName) + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Organisation</td><td style="padding:6px 0">' + esc(referrerOrg || 'Not provided') + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Phone</td><td style="padding:6px 0">' + esc(referrerPhone || 'Not provided') + '</td></tr>',
    '<tr><td style="padding:6px 0;color:#666">Email</td><td style="padding:6px 0">' + esc(referrerEmail || 'Not provided') + '</td></tr>',
    '</table>',
    '</div>',
    '<div style="background:#f5f1eb;padding:16px 24px;font-size:12px;color:#666;text-align:center">',
    'Received: ' + new Date().toLocaleString('en-AU', { timeZone: 'Australia/Melbourne' }) + ' AEST &nbsp;|&nbsp; Gigi Care Admin Portal',
    '</div>',
    '</div>'
  ].join('');

  const payload = {
    from: 'Gigi Care Referral Portal <referrals@gigicare.com.au>',
    to: [ADMIN_EMAIL],
    reply_to: referrerEmail || 'referrals@gigicare.com.au',
    subject: '[' + urgency.toUpperCase() + '] New Referral: ' + clientName,
    html: html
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
        headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' },
        body: JSON.stringify({ success: true })
      };
    }
    const errText = await res.text();
    console.error('Resend error:', res.status, errText);
    return { statusCode: 502, body: JSON.stringify({ error: 'Email failed' }) };

  } catch (err) {
    console.error('referral-notify error:', err.message);
    return { statusCode: 500, body: JSON.stringify({ error: 'Internal error' }) };
  }
};
