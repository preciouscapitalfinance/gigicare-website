// Cloudflare Pages Function: /functions/create-payment-intent
// Creates a Stripe PaymentIntent for family portal invoice payments
// STRIPE_SECRET_KEY is set in Cloudflare Pages → Settings → Environment variables

export async function onRequestPost(context) {
  const { request, env } = context;

  const STRIPE_SECRET_KEY = env.STRIPE_SECRET_KEY;
  if (!STRIPE_SECRET_KEY) {
    return new Response(JSON.stringify({ error: 'Payment service not configured' }), { status: 500 });
  }

  let body;
  try {
    body = await request.json();
  } catch {
    return new Response(JSON.stringify({ error: 'Invalid JSON body' }), { status: 400 });
  }

  const { amount, currency, description, clientName, invoiceId } = body;

  if (!amount || typeof amount !== 'number' || amount < 50) {
    return new Response(JSON.stringify({ error: 'Invalid amount — must be a number in cents (minimum 50)' }), { status: 400 });
  }
  if (!clientName || !invoiceId) {
    return new Response(JSON.stringify({ error: 'Missing clientName or invoiceId' }), { status: 400 });
  }

  const cur = (currency || 'aud').toLowerCase();
  if (cur !== 'aud') {
    return new Response(JSON.stringify({ error: 'Only AUD is supported' }), { status: 400 });
  }

  const params = new URLSearchParams({
    amount: String(Math.round(amount)),
    currency: cur,
    description: description || ('Gigi Care Invoice #' + invoiceId),
    'metadata[invoiceId]': invoiceId,
    'metadata[clientName]': clientName,
    'metadata[source]': 'family_portal',
    'automatic_payment_methods[enabled]': 'true'
  });

  try {
    const response = await fetch('https://api.stripe.com/v1/payment_intents', {
      method: 'POST',
      headers: {
        'Authorization': 'Bearer ' + STRIPE_SECRET_KEY,
        'Content-Type': 'application/x-www-form-urlencoded'
      },
      body: params.toString()
    });

    const data = await response.json();

    if (!response.ok) {
      console.error('Stripe error:', data.error);
      return new Response(
        JSON.stringify({ error: data.error?.message || 'Payment intent creation failed' }),
        { status: 502 }
      );
    }

    // Return only the client_secret — never the full intent object
    return new Response(JSON.stringify({
      clientSecret: data.client_secret,
      intentId: data.id,
      amount: data.amount,
      currency: data.currency
    }), {
      status: 200,
      headers: { 'Content-Type': 'application/json' }
    });

  } catch (err) {
    console.error('create-payment-intent error:', err.message);
    return new Response(JSON.stringify({ error: 'Internal server error' }), { status: 500 });
  }
}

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
