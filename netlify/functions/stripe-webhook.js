// Netlify Function: stripe-webhook
// Receives Stripe payment events and updates Supabase records
// Configure webhook in Stripe Dashboard → Developers → Webhooks
// Endpoint URL: https://your-netlify-site.netlify.app/.netlify/functions/stripe-webhook (update to custom domain once connected)
// Events: payment_intent.succeeded, payment_intent.payment_failed

const crypto = require('crypto');

exports.handler = async (event) => {
  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, body: 'Method not allowed' };
  }

  const STRIPE_WEBHOOK_SECRET = process.env.STRIPE_WEBHOOK_SECRET;
  const SUPABASE_URL = process.env.SUPABASE_URL;
  const SUPABASE_SERVICE_KEY = process.env.SUPABASE_SERVICE_KEY;

  if (!SUPABASE_URL || !SUPABASE_SERVICE_KEY) {
    console.error('Missing Supabase env vars');
    return { statusCode: 500, body: 'Server configuration error' };
  }

  const rawBody = event.body;

  // Verify Stripe signature
  if (STRIPE_WEBHOOK_SECRET) {
    const sig = event.headers['stripe-signature'];
    if (!sig) {
      return { statusCode: 400, body: 'Missing stripe-signature header' };
    }

    const parts = {};
    sig.split(',').forEach(part => {
      const [k, v] = part.split('=');
      parts[k] = v;
    });

    const timestamp = parts['t'];
    const receivedSig = parts['v1'];

    // 5-minute timestamp tolerance
    if (Math.abs(Date.now() / 1000 - parseInt(timestamp)) > 300) {
      return { statusCode: 400, body: 'Webhook timestamp too old' };
    }

    // HMAC-SHA256 verification using Node.js crypto
    const signedPayload = timestamp + '.' + rawBody;
    const expectedSig = crypto
      .createHmac('sha256', STRIPE_WEBHOOK_SECRET)
      .update(signedPayload)
      .digest('hex');

    if (receivedSig !== expectedSig) {
      return { statusCode: 400, body: 'Invalid stripe signature' };
    }
  }

  let stripeEvent;
  try {
    stripeEvent = JSON.parse(rawBody);
  } catch {
    return { statusCode: 400, body: 'Invalid JSON' };
  }

  const intent = stripeEvent.data?.object;
  const invoiceId = intent?.metadata?.invoiceId;

  switch (stripeEvent.type) {

    case 'payment_intent.succeeded': {
      console.log('Payment succeeded:', intent.id, 'Invoice:', invoiceId);

      if (invoiceId) {
        try {
          const res = await fetch(SUPABASE_URL + '/rest/v1/invoices?id=eq.' + invoiceId, {
            method: 'PATCH',
            headers: {
              'apikey': SUPABASE_SERVICE_KEY,
              'Authorization': 'Bearer ' + SUPABASE_SERVICE_KEY,
              'Content-Type': 'application/json',
              'Prefer': 'return=minimal'
            },
            body: JSON.stringify({
              payment_status: 'paid',
              stripe_payment_intent: intent.id,
              paid_at: new Date().toISOString(),
              amount_paid: intent.amount
            })
          });
          if (!res.ok) console.error('Supabase invoice update failed:', res.status);
        } catch (err) {
          console.error('Supabase update error:', err.message);
        }
      }
      break;
    }

    case 'payment_intent.payment_failed': {
      console.log('Payment failed:', intent.id, 'Invoice:', invoiceId);
      const failReason = intent?.last_payment_error?.message || 'Unknown error';

      if (invoiceId) {
        try {
          await fetch(SUPABASE_URL + '/rest/v1/invoices?id=eq.' + invoiceId, {
            method: 'PATCH',
            headers: {
              'apikey': SUPABASE_SERVICE_KEY,
              'Authorization': 'Bearer ' + SUPABASE_SERVICE_KEY,
              'Content-Type': 'application/json',
              'Prefer': 'return=minimal'
            },
            body: JSON.stringify({
              payment_status: 'failed',
              payment_failure_reason: failReason
            })
          });
        } catch (err) {
          console.error('Supabase update error:', err.message);
        }
      }
      break;
    }

    default:
      console.log('Unhandled Stripe event:', stripeEvent.type);
  }

  // Always return 200 — Stripe retries until it gets 2xx
  return { statusCode: 200, body: JSON.stringify({ received: true }) };
};
