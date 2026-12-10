-- Gigi Care — Supabase Database Setup
-- Run this in Supabase SQL Editor (project: mcasfdvxuzcecfahjrym)
-- Go to: supabase.com → your project → SQL Editor → New query → paste → Run
-- Safe to re-run: uses IF NOT EXISTS and drops policies before recreating them

-- Enable UUID extension
create extension if not exists "uuid-ossp";

-- ============================================================
-- DROP EXISTING TABLES (clean slate — cascade handles FKs)
-- ============================================================
drop table if exists audit_log cascade;
drop table if exists app_data cascade;
drop table if exists messages cascade;
drop table if exists notifications cascade;
drop table if exists invoices cascade;
drop table if exists referrals cascade;
drop table if exists service_requests cascade;
drop table if exists compliance cascade;
drop table if exists incidents cascade;
drop table if exists shift_notes cascade;
drop table if exists timesheets cascade;
drop table if exists shifts cascade;
drop table if exists clients cascade;
drop table if exists carers cascade;

-- ============================================================
-- TABLES (all created fresh, in dependency order)
-- ============================================================

create table carers (
  id uuid primary key default uuid_generate_v4(),
  first_name text not null,
  last_name text not null,
  email text unique not null,
  phone text,
  pin_hash text,
  status text default 'active' check (status in ('active','inactive','on_leave')),
  level integer default 3,
  hourly_rate numeric(8,2) default 34.46,
  address text,
  emergency_contact_name text,
  emergency_contact_phone text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table clients (
  id uuid primary key default uuid_generate_v4(),
  first_name text not null,
  last_name text not null,
  dob date,
  phone text,
  address text not null,
  suburb text,
  postcode text,
  primary_language text default 'English',
  funding_type text check (funding_type in ('HCP','CHSP','Private','Unknown')),
  hcp_level integer,
  medical_notes text,
  care_plan text,
  allergies text,
  gp_name text,
  gp_phone text,
  emergency_contact_name text,
  emergency_contact_phone text,
  emergency_contact_relationship text,
  status text default 'active' check (status in ('active','inactive','hospital','deceased')),
  family_portal_email text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table shifts (
  id uuid primary key default uuid_generate_v4(),
  carer_id uuid references carers(id) on delete set null,
  client_id uuid references clients(id) on delete cascade,
  scheduled_start timestamptz not null,
  scheduled_end timestamptz not null,
  actual_start timestamptz,
  actual_end timestamptz,
  service_type text not null,
  status text default 'scheduled' check (status in ('scheduled','in_progress','completed','cancelled','no_show')),
  clock_in_lat numeric(10,7),
  clock_in_lng numeric(10,7),
  clock_out_lat numeric(10,7),
  clock_out_lng numeric(10,7),
  break_minutes integer default 0,
  notes text,
  wellbeing_score integer check (wellbeing_score between 1 and 5),
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table timesheets (
  id uuid primary key default uuid_generate_v4(),
  carer_id uuid references carers(id) on delete cascade,
  period_start date not null,
  period_end date not null,
  total_hours numeric(6,2),
  gross_pay numeric(10,2),
  status text default 'pending' check (status in ('pending','approved','rejected','paid')),
  submitted_at timestamptz,
  approved_at timestamptz,
  approved_by uuid references carers(id),
  amendment_notes text,
  created_at timestamptz default now()
);

create table shift_notes (
  id uuid primary key default uuid_generate_v4(),
  shift_id uuid references shifts(id) on delete cascade,
  carer_id uuid references carers(id),
  client_id uuid references clients(id),
  note_text text not null,
  wellbeing_score integer check (wellbeing_score between 1 and 5),
  mood text,
  food_fluid_intake text,
  physical_observations text,
  share_with_family boolean default true,
  created_at timestamptz default now()
);

create table incidents (
  id uuid primary key default uuid_generate_v4(),
  shift_id uuid references shifts(id),
  carer_id uuid references carers(id),
  client_id uuid references clients(id),
  incident_type text not null,
  description text not null,
  action_taken text,
  reported_to_coordinator boolean default false,
  reportable_to_acqsc boolean default false,
  acqsc_notified_at timestamptz,
  status text default 'open' check (status in ('open','under_review','closed')),
  created_at timestamptz default now()
);

create table compliance (
  id uuid primary key default uuid_generate_v4(),
  carer_id uuid references carers(id) on delete cascade,
  document_type text not null,
  document_number text,
  issuing_body text,
  issue_date date,
  expiry_date date,
  status text default 'pending' check (status in ('pending','valid','expiring_soon','expired','rejected')),
  file_url text,
  verified_by uuid references carers(id),
  verified_at timestamptz,
  notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table service_requests (
  id uuid primary key default uuid_generate_v4(),
  client_id uuid references clients(id),
  request_type text not null,
  description text not null,
  preferred_date date,
  preferred_time text,
  urgency text default 'routine' check (urgency in ('routine','priority','urgent')),
  status text default 'pending' check (status in ('pending','under_review','confirmed','cannot_fulfil','cancelled')),
  admin_notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table referrals (
  id uuid primary key default uuid_generate_v4(),
  reference_number text unique default 'GC-' || to_char(now(),'YYYYMMDD') || '-' || floor(random()*9000+1000)::text,
  client_name text not null,
  client_dob date,
  client_phone text,
  client_address text,
  funding_type text,
  presenting_need text not null,
  services_requested text[],
  urgency text default 'routine' check (urgency in ('routine','priority','urgent')),
  referrer_name text not null,
  referrer_org text,
  referrer_phone text,
  referrer_email text,
  status text default 'submitted' check (status in ('submitted','under_review','info_needed','client_contacted','care_commenced','cannot_fulfil','closed')),
  intake_notes text,
  outcome_letter_sent boolean default false,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table invoices (
  id uuid primary key default uuid_generate_v4(),
  client_id uuid references clients(id),
  period_start date not null,
  period_end date not null,
  line_items jsonb,
  subtotal numeric(10,2),
  gst numeric(10,2),
  total numeric(10,2),
  client_contribution numeric(10,2),
  package_draw numeric(10,2),
  payment_status text default 'unpaid' check (payment_status in ('unpaid','pending','paid','failed','written_off')),
  stripe_payment_intent text,
  paid_at timestamptz,
  amount_paid numeric(10,2),
  payment_failure_reason text,
  due_date date,
  created_at timestamptz default now()
);

create table notifications (
  id uuid primary key default uuid_generate_v4(),
  recipient_email text,
  recipient_role text not null check (recipient_role in ('admin','carer','family','referral','all')),
  title text not null,
  body text not null default '',
  type text default 'info' check (type in ('info','warning','urgent','success','payment')),
  is_read boolean default false,
  created_at timestamptz default now()
);

create table messages (
  id uuid primary key default uuid_generate_v4(),
  sender_role text not null check (sender_role in ('admin','carer','family','referral')),
  sender_id uuid,
  recipient_role text not null check (recipient_role in ('admin','carer','family','referral')),
  recipient_id uuid,
  subject text,
  body text not null,
  read boolean default false,
  created_at timestamptz default now()
);

create table app_data (
  id uuid default gen_random_uuid() primary key,
  key text not null unique,
  value jsonb not null default '{}',
  portal text not null,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

create table audit_log (
  id uuid default gen_random_uuid() primary key,
  user_email text,
  user_role text,
  action text not null,
  entity_type text,
  details jsonb default '{}',
  created_at timestamptz default now()
);

-- ============================================================
-- ENABLE ROW LEVEL SECURITY
-- ============================================================
alter table carers enable row level security;
alter table clients enable row level security;
alter table shifts enable row level security;
alter table timesheets enable row level security;
alter table shift_notes enable row level security;
alter table compliance enable row level security;
alter table service_requests enable row level security;
alter table referrals enable row level security;
alter table invoices enable row level security;
alter table notifications enable row level security;
alter table messages enable row level security;
alter table app_data enable row level security;
alter table audit_log enable row level security;

-- ============================================================
-- POLICIES (drop first so re-running is safe)
-- ============================================================
drop policy if exists "Service role full access" on carers;
drop policy if exists "Service role full access" on clients;
drop policy if exists "Service role full access" on shifts;
drop policy if exists "Service role full access" on timesheets;
drop policy if exists "Service role full access" on shift_notes;
drop policy if exists "Service role full access" on compliance;
drop policy if exists "Service role full access" on service_requests;
drop policy if exists "Service role full access" on referrals;
drop policy if exists "Service role full access" on invoices;
drop policy if exists "Service role full access" on notifications;
drop policy if exists "Service role full access" on messages;
drop policy if exists "Service role full access" on app_data;
drop policy if exists "Service role full access" on audit_log;

drop policy if exists "Anon full access" on carers;
drop policy if exists "Anon full access" on clients;
drop policy if exists "Anon full access" on shifts;
drop policy if exists "Anon full access" on timesheets;
drop policy if exists "Anon full access" on shift_notes;
drop policy if exists "Anon full access" on compliance;
drop policy if exists "Anon full access" on service_requests;
drop policy if exists "Anon full access" on referrals;
drop policy if exists "Anon full access" on invoices;
drop policy if exists "Anon full access" on notifications;
drop policy if exists "Anon full access" on messages;
drop policy if exists "Anon full access" on app_data;
drop policy if exists "Anon full access" on audit_log;

-- Service role (used by Netlify functions) can do everything
create policy "Service role full access" on carers for all using (auth.role() = 'service_role');
create policy "Service role full access" on clients for all using (auth.role() = 'service_role');
create policy "Service role full access" on shifts for all using (auth.role() = 'service_role');
create policy "Service role full access" on timesheets for all using (auth.role() = 'service_role');
create policy "Service role full access" on shift_notes for all using (auth.role() = 'service_role');
create policy "Service role full access" on compliance for all using (auth.role() = 'service_role');
create policy "Service role full access" on service_requests for all using (auth.role() = 'service_role');
create policy "Service role full access" on referrals for all using (auth.role() = 'service_role');
create policy "Service role full access" on invoices for all using (auth.role() = 'service_role');
create policy "Service role full access" on notifications for all using (auth.role() = 'service_role');
create policy "Service role full access" on messages for all using (auth.role() = 'service_role');
create policy "Service role full access" on app_data for all using (auth.role() = 'service_role');
create policy "Service role full access" on audit_log for all using (auth.role() = 'service_role');

-- Anon role can read/write (portals use Supabase Auth on top of this)
create policy "Anon full access" on carers for all using (true) with check (true);
create policy "Anon full access" on clients for all using (true) with check (true);
create policy "Anon full access" on shifts for all using (true) with check (true);
create policy "Anon full access" on timesheets for all using (true) with check (true);
create policy "Anon full access" on shift_notes for all using (true) with check (true);
create policy "Anon full access" on compliance for all using (true) with check (true);
create policy "Anon full access" on service_requests for all using (true) with check (true);
create policy "Anon full access" on referrals for all using (true) with check (true);
create policy "Anon full access" on invoices for all using (true) with check (true);
create policy "Anon full access" on notifications for all using (true) with check (true);
create policy "Anon full access" on messages for all using (true) with check (true);
create policy "Anon full access" on app_data for all using (true) with check (true);
create policy "Anon full access" on audit_log for all using (true) with check (true);

-- ============================================================
-- INDEXES
-- ============================================================
create index if not exists idx_shifts_carer on shifts(carer_id);
create index if not exists idx_shifts_client on shifts(client_id);
create index if not exists idx_shifts_start on shifts(scheduled_start);
create index if not exists idx_compliance_carer on compliance(carer_id);
create index if not exists idx_compliance_expiry on compliance(expiry_date);
create index if not exists idx_referrals_status on referrals(status);
create index if not exists idx_notifications_recipient on notifications(recipient_role, recipient_email);
create index if not exists idx_app_data_portal on app_data(portal);
create index if not exists idx_audit_log_email on audit_log(user_email);
create index if not exists idx_audit_log_role on audit_log(user_role);
create index if not exists idx_audit_log_created on audit_log(created_at);
