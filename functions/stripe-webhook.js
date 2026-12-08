// Cloudflare Pages Function: /functions/stripe-webhook
// Receives Stripe payment events and updates Supabase records
// Configure webhook in Stripe Dashboard → Developers → Webhooks
// Endpoint URL: https://gigicare.com.au/functions/stripe-webhook
// Events: payment_intent.succeeded, payment_intent.payment_failed

export async function onRequestPost(context) {
  const { request, env } = context;

  const STRIPE_WEBHOOK_SECRET = env.STRIPE_WEBHOOK_SECRET;
  const SUPABASE_URL = env.SUPABASE_URL;
  const SUPABASE_SERVICE_KEY = env.SUPABASE_SERVICE_KEY;

  if (!SUPABASE_URL || !SUPABASE_SERVICE_KEY) {
    console.error('Missing Supabase env vars');
    return new Response('Server configuration error', { status: 500 });
  }

  const rawBody = await request.text();

  // Verify Stripe signature using Web Crypto API (Cloudflare Workers runtime)
  if (STRIPE_WEBHOOK_SECRET) {
    const sig = request.headers.get('stripe-signature');
    if (!sig) {
      return new Response('Missing stripe-signature header', { status: 400 });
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
      return new Response('Webhook timestamp too old', { status: 400 });
    }

    // HMAC-SHA256 verification using Web Crypto
    const encoder = new TextEncoder();
    const keyMaterial = await crypto.subtle.importKey(
      'raw',
      encoder.encode(STRIPE_WEBHOOK_SECRET),
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['sign']
    );
    const signedPayload = timestamp + '.' + rawBody;
    const sigBuffer = await crypto.subtle.sign('HMAC', keyMaterial, encoder.encode(signedPayload));
    const expectedSig = Array.from(new Uint8Array(sigBuffer))
      .map(b => b.toString(16).padStart(2, '0'))
      .join('');

    if (receivedSig !== expectedSig) {
      return new Response('Invalid stripe signature', { status: 400 });
    }
  }

  let stripeEvent;
  try {
    stripeEvent = JSON.parse(rawBody);
  } catch {
    return new Response('Invalid JSON', { status: 400 });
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
  return new Response(JSON.stringify({ received: true }), { status: 200 });
}
