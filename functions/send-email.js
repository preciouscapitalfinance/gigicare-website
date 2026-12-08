// Cloudflare Pages Function: /functions/send-email
// Called from portals to send transactional emails via SendGrid
// SENDGRID_API_KEY is set in Cloudflare Pages → Settings → Environment variables

export async function onRequestPost(context) {
  const { request, env } = context;

  const SENDGRID_API_KEY = env.SENDGRID_API_KEY;
  if (!SENDGRID_API_KEY) {
    return new Response(JSON.stringify({ error: 'Email service not configured' }), { status: 500 });
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return new Response(JSON.stringify({ error: 'Invalid JSON' }), { status: 400 });
  }

  const { type, to, subject, body: emailBody, html } = body;

  if (!to || !subject) {
    return new Response(JSON.stringify({ error: 'Missing required fields: to, subject' }), { status: 400 });
  }

  // Basic email validation
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) {
    return new Response(JSON.stringify({ error: 'Invalid email address' }), { status: 400 });
  }

  // Sender details by email type
  const senders = {
    service_request: { name: 'Gigi Care Admin', email: 'hello@gigicare.com.au' },
    carer_notification: { name: 'Gigi Care Roster', email: 'roster@gigicare.com.au' },
    family_update: { name: 'Gigi Care Family Portal', email: 'family@gigicare.com.au' },
    referral_confirmation: { name: 'Gigi Care Referrals', email: 'referrals@gigicare.com.au' },
    invoice: { name: 'Gigi Care Billing', email: 'billing@gigicare.com.au' }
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
      return new Response(JSON.stringify({ success: true }), { status: 200 });
    }
    const errText = await res.text();
    console.error('SendGrid error:', res.status, errText);
    return new Response(JSON.stringify({ error: 'Email delivery failed' }), { status: 502 });

  } catch (err) {
    console.error('send-email error:', err.message);
    return new Response(JSON.stringify({ error: 'Internal error' }), { status: 500 });
  }
}

// Handle CORS preflight
export async function onRequestOptions() {
  return new Response(null, {
    status: 204,
    headers: {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type'
    }
  });
}
