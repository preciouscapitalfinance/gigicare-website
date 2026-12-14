-- ============================================================
-- GIGI CARE AUSTRALIA — SUPABASE DATABASE SCHEMA
-- Precious Solace Pty Ltd t/as Gigi Care Australia
-- ABN: 28 691 586 099 | ACN: 691 586 099
-- Private home care provider — no government funding
-- Run this in Supabase SQL Editor (project: mcasfdvxuzcecfahjrym)
-- ============================================================

-- Enable UUID extension
create extension if not exists "uuid-ossp";

-- ============================================================
-- CLEAN SLATE — drop everything so re-runs always work cleanly
-- (safe on a fresh project; on a live system remove this block)
-- ============================================================

-- Drop views first (they depend on tables)
drop view if exists v_active_clients cascade;
drop view if exists v_carer_compliance_status cascade;
drop view if exists v_weekly_revenue cascade;
drop view if exists v_invoice_aging cascade;

-- Drop trigger + functions
drop trigger if exists on_auth_user_created on auth.users;
drop trigger if exists trg_clients_updated on clients;
drop trigger if exists trg_carers_updated on carers;
drop trigger if exists trg_shifts_updated on shifts;
drop trigger if exists trg_invoices_updated on invoices;
drop trigger if exists trg_incidents_updated on incidents;
drop trigger if exists trg_complaints_updated on complaints;
drop trigger if exists trg_service_requests_updated on service_requests;
drop trigger if exists trg_enquiries_updated on enquiries;
drop trigger if exists trg_legal_documents_updated on legal_documents;
drop trigger if exists trg_compliance_updated on compliance;
drop trigger if exists trg_carer_cert_check on carers;

drop function if exists handle_new_user() cascade;
drop function if exists update_updated_at() cascade;
drop function if exists check_carer_cert_expiry() cascade;

-- Drop tables — CASCADE handles FK dependencies automatically
drop table if exists referral_client_updates cascade;
drop table if exists care_plans cascade;
drop table if exists referral_leads cascade;
drop table if exists referral_partners cascade;
drop table if exists payments cascade;
drop table if exists owner_metrics_cache cascade;
drop table if exists google_review_prompts cascade;
drop table if exists client_matching_preferences cascade;
drop table if exists carer_matching_profiles cascade;
drop table if exists visit_summaries cascade;
drop table if exists family_feedback cascade;
drop table if exists carer_training cascade;
drop table if exists quotes cascade;
drop table if exists enquiries cascade;
drop table if exists breach_register cascade;
drop table if exists data_access_log cascade;
drop table if exists open_disclosures cascade;
drop table if exists policies cascade;
drop table if exists insurance_records cascade;
drop table if exists consent_records cascade;
drop table if exists legal_documents cascade;
drop table if exists audit_log cascade;
drop table if exists app_data cascade;
drop table if exists care_stories cascade;
drop table if exists notifications cascade;
drop table if exists messages cascade;
drop table if exists compliance cascade;
drop table if exists risk_assessments cascade;
drop table if exists vitals cascade;
drop table if exists medication_admin_log cascade;
drop table if exists medications cascade;
drop table if exists complaints cascade;
drop table if exists incidents cascade;
drop table if exists shift_notes cascade;
drop table if exists invoices cascade;
drop table if exists referrals cascade;
drop table if exists service_requests cascade;
drop table if exists timesheets cascade;
drop table if exists shifts cascade;
drop table if exists carers cascade;
drop table if exists clients cascade;
drop table if exists profiles cascade;

-- ============================================================
-- PROFILES TABLE (links Supabase Auth users to roles)
-- ============================================================

create table if not exists profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  full_name  text,
  role       text not null default 'carer'
               check (role in ('admin','owner','carer','family','client','referral')),
  phone      text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

alter table profiles enable row level security;

create policy "Users read own profile" on profiles
  for select using (auth.uid() = id);

create policy "Admin owner read all profiles" on profiles
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "Users update own profile" on profiles
  for update using (auth.uid() = id);

-- Auto-create profile row when a new auth user is created
create or replace function handle_new_user()
returns trigger as $$
begin
  insert into profiles (id, full_name, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.email),
    coalesce(new.raw_user_meta_data->>'portal', 'carer')
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

create or replace trigger on_auth_user_created
  after insert on auth.users
  for each row execute function handle_new_user();

-- ============================================================
-- CORE TABLES
-- ============================================================

-- CLIENTS
create table if not exists clients (
  id                              uuid primary key default uuid_generate_v4(),
  full_name                       text not null,
  dob                             date,
  phone                           text,
  email                           text,
  address                         text,
  suburb                          text,
  postcode                        text,
  emergency_contact_name          text,
  emergency_contact_phone         text,
  emergency_contact_relationship  text,
  funding_type                    text default 'Private',
  status                          text default 'active',       -- active, assessment, inactive, deceased
  care_level                      text,                        -- Standard, Complex, Palliative
  primary_diagnosis               text,
  secondary_diagnosis             text,
  allergies                       text,
  preferred_language              text default 'English',
  preferred_carer_gender          text,
  gp_name                         text,
  gp_phone                        text,
  gp_practice                     text,
  care_notes                      text,
  photo_consent                   boolean default false,
  key_access_code                 text,
  manual_handling_notes           text,
  advance_care_directive_on_file  boolean default false,
  power_of_attorney_name          text,
  power_of_attorney_phone         text,
  lifetime_value                  numeric(10,2) default 0,
  acquisition_source              text,
  risk_score                      integer default 1 check (risk_score between 1 and 5),
  weekly_hours                    numeric(5,2) default 0,
  weekly_rate                     numeric(10,2) default 0,
  joined_date                     date,
  created_at                      timestamptz default now(),
  updated_at                      timestamptz default now()
);

-- CARERS
create table if not exists carers (
  id                        uuid primary key default uuid_generate_v4(),
  full_name                 text not null,
  phone                     text,
  email                     text,
  address                   text,
  suburb                    text,
  date_of_birth             date,
  gender                    text,
  employment_type           text default 'Casual',      -- Casual, Part-time, Full-time, Contractor
  schads_level              text default 'Level 2',     -- Level 1 through Level 7
  hourly_rate               numeric(8,2),
  status                    text default 'active',       -- active, on_leave, inactive, blocked
  blocked                   boolean default false,
  block_reason              text,
  -- Certifications
  police_check_number       text,
  police_check_expiry       date,
  wwcc_number               text,
  wwcc_expiry               date,
  ndis_screening_number     text,
  ndis_screening_expiry     date,
  first_aid_expiry          date,
  cpr_expiry                date,
  manual_handling_expiry    date,
  infection_control_expiry  date,
  drivers_licence_expiry    date,
  car_insurance_expiry      date,
  car_rego_expiry           date,
  visa_type                 text,
  visa_expiry               date,
  -- Skills & profile
  qualifications            text,
  languages                 text[],
  skills                    text[],
  preferred_suburbs         text[],
  max_travel_km             integer default 20,
  -- Performance metrics
  nps_score                 numeric(4,2),
  avg_family_rating         numeric(4,2),
  hours_ytd                 numeric(8,2) default 0,
  -- Dates
  start_date                date,
  created_at                timestamptz default now(),
  updated_at                timestamptz default now()
);

-- SHIFTS
create table if not exists shifts (
  id                  uuid primary key default uuid_generate_v4(),
  client_id           uuid references clients(id) on delete set null,
  carer_id            uuid references carers(id) on delete set null,
  scheduled_start     timestamptz not null,
  scheduled_end       timestamptz,
  duration_hours      numeric(5,2),
  shift_type          text,         -- personal_care, complex_care, domestic, social_support, transport, respite, nursing
  status              text default 'scheduled',  -- scheduled, in_progress, completed, cancelled, no_show
  notes               text,
  travel_km           numeric(6,2),
  travel_time_mins    integer,
  family_rating       integer check (family_rating between 1 and 5),
  family_comment      text,
  visit_summary_sent  boolean default false,
  clock_in_time       timestamptz,
  clock_in_lat        numeric(10,8),
  clock_in_lng        numeric(11,8),
  clock_out_time      timestamptz,
  clock_out_lat       numeric(10,8),
  clock_out_lng       numeric(11,8),
  created_at          timestamptz default now(),
  updated_at          timestamptz default now()
);

-- TIMESHEETS
create table if not exists timesheets (
  id                     uuid primary key default uuid_generate_v4(),
  carer_id               uuid references carers(id) on delete set null,
  shift_id               uuid references shifts(id) on delete set null,
  period_start           date,
  period_end             date,
  date                   date not null,
  hours_worked           numeric(5,2) not null,
  hourly_rate            numeric(8,2) not null,
  saturday_hours         numeric(5,2) default 0,
  sunday_hours           numeric(5,2) default 0,
  public_holiday_hours   numeric(5,2) default 0,
  overtime_hours         numeric(5,2) default 0,
  gross_pay              numeric(10,2) not null,
  superannuation         numeric(10,2),
  status                 text default 'pending',  -- pending, approved, rejected, paid
  submitted_at           timestamptz default now(),
  approved_by            text,
  approved_at            timestamptz,
  rejected_reason        text,
  signature_data         text,
  notes                  text,
  created_at             timestamptz default now()
);

-- SHIFT NOTES
create table if not exists shift_notes (
  id               uuid primary key default uuid_generate_v4(),
  shift_id         uuid references shifts(id) on delete cascade,
  client_id        uuid references clients(id) on delete set null,
  carer_id         uuid references carers(id) on delete set null,
  note_text        text not null,
  note_category    text,   -- ADLs, Mood, Appetite, Mobility, Medication, Clinical, Social, Safety, Other
  mood_rating      integer check (mood_rating between 1 and 5),
  appetite_rating  integer check (appetite_rating between 1 and 5),
  mobility_rating  integer check (mobility_rating between 1 and 5),
  flags            text[], -- fell, refused_medication, agitated, confused, skin_concern, pain, other
  created_at       timestamptz default now()
);

-- SERVICE REQUESTS
create table if not exists service_requests (
  id                       uuid primary key default uuid_generate_v4(),
  client_name              text not null,
  client_phone             text,
  client_email             text,
  client_dob               date,
  client_address           text,
  care_needs               text,
  funding_type             text default 'Private',
  status                   text default 'New',      -- New, Assessment, Quote Sent, Active, Closed, Lost
  source                   text default 'Website',  -- Website, Referral, Phone, Walk-in, Google, Social Media
  referral_partner_id      uuid,
  assigned_coordinator_id  uuid references carers(id) on delete set null,
  home_visit_date          date,
  quote_id                 uuid,
  notes                    text,
  received_at              timestamptz default now(),
  updated_at               timestamptz default now()
);

-- REFERRALS
create table if not exists referrals (
  id                   uuid primary key default uuid_generate_v4(),
  referrer_id          uuid,  -- auth user id of the referral partner
  partner_id           uuid,  -- same as referrer_id, alias
  partner_name         text,
  partner_organisation text,
  partner_email        text,
  partner_phone        text,
  client_first_name    text,
  client_last_name     text,
  client_name          text generated always as (coalesce(client_first_name,'') || ' ' || coalesce(client_last_name,'')) stored,
  client_dob           date,
  client_phone         text,
  client_email         text,
  client_address       text,
  care_needs           text,
  urgency              text default 'standard',  -- standard, urgent, emergency
  status               text default 'new',       -- new, assessment, accepted, active, declined, waitlist
  received_at          timestamptz default now(),
  accepted_at          timestamptz,
  first_visit_date     date,
  notes                text,
  created_at           timestamptz default now()
);

-- INVOICES
create table if not exists invoices (
  id                        uuid primary key default uuid_generate_v4(),
  client_id                 uuid references clients(id) on delete set null,
  invoice_number            text unique not null,
  invoice_date              date not null,
  due_date                  date not null,
  period_start              date,
  period_end                date,
  line_items                jsonb,
  subtotal                  numeric(10,2) default 0,
  gst                       numeric(10,2) default 0,
  total_amount              numeric(10,2) not null default 0,
  status                    text default 'draft',  -- draft, sent, paid, overdue, cancelled
  paid_at                   timestamptz,
  payment_method            text,
  stripe_payment_intent_id  text,
  stripe_invoice_id         text,
  pdf_url                   text,
  notes                     text,
  created_at                timestamptz default now(),
  updated_at                timestamptz default now()
);

-- INCIDENTS
create table if not exists incidents (
  id                      uuid primary key default uuid_generate_v4(),
  shift_id                uuid references shifts(id) on delete set null,
  client_id               uuid references clients(id) on delete set null,
  carer_id                uuid references carers(id) on delete set null,
  incident_date           timestamptz not null,
  incident_type           text,  -- Fall, Medication Error, Injury, Aggressive Behaviour, Environmental Hazard, Near Miss, Other
  severity                text default 'Minor',  -- Near Miss, Minor, Moderate, Major, Critical
  description             text not null,
  immediate_actions       text,
  witnesses               text,
  ambulance_called        boolean default false,
  ambulance_time          timestamptz,
  family_notified         boolean default false,
  family_notified_at      timestamptz,
  family_notified_by      text,
  gp_notified             boolean default false,
  gp_notified_at          timestamptz,
  root_cause              text,
  preventive_actions      text,
  follow_up_date          date,
  follow_up_completed     boolean default false,
  open_disclosure_id      uuid,
  signed_by_carer         text,
  signed_by_carer_at      timestamptz,
  signed_by_manager       text,
  signed_by_manager_at    timestamptz,
  status                  text default 'Open',  -- Open, Under Review, Closed
  created_at              timestamptz default now(),
  updated_at              timestamptz default now()
);

-- COMPLAINTS
create table if not exists complaints (
  id                    uuid primary key default uuid_generate_v4(),
  client_id             uuid references clients(id) on delete set null,
  carer_id              uuid references carers(id) on delete set null,
  received_date         date not null,
  received_method       text,  -- Phone, Email, Portal, Verbal, Anonymous
  complainant_name      text,
  complainant_contact   text,
  category              text,  -- Care Quality, Carer Behaviour, Billing, Scheduling, Communication, Privacy, Other
  description           text not null,
  investigation_log     jsonb default '[]',
  resolution_offered    text,
  complainant_accepted  boolean,
  status                text default 'Open',  -- Open, Under Investigation, Resolved, Escalated, Withdrawn
  acknowledged_at       timestamptz,
  resolved_at           timestamptz,
  outcome               text,
  created_at            timestamptz default now(),
  updated_at            timestamptz default now()
);

-- MEDICATIONS
create table if not exists medications (
  id                 uuid primary key default uuid_generate_v4(),
  client_id          uuid references clients(id) on delete cascade,
  medication_name    text not null,
  dose               text,
  route              text,
  frequency          text,
  prescribing_doctor text,
  start_date         date,
  end_date           date,
  notes              text,
  active             boolean default true,
  created_at         timestamptz default now()
);

-- MEDICATION ADMINISTRATION LOG
create table if not exists medication_admin_log (
  id              uuid primary key default uuid_generate_v4(),
  shift_id        uuid references shifts(id) on delete set null,
  client_id       uuid references clients(id) on delete set null,
  carer_id        uuid references carers(id) on delete set null,
  medication_id   uuid references medications(id) on delete set null,
  administered_at timestamptz not null,
  administered    boolean default true,
  refused         boolean default false,
  notes           text,
  created_at      timestamptz default now()
);

-- VITALS
create table if not exists vitals (
  id                       uuid primary key default uuid_generate_v4(),
  shift_id                 uuid references shifts(id) on delete set null,
  client_id                uuid references clients(id) on delete set null,
  carer_id                 uuid references carers(id) on delete set null,
  recorded_at              timestamptz not null,
  blood_pressure_systolic  integer,
  blood_pressure_diastolic integer,
  pulse                    integer,
  temperature              numeric(4,1),
  oxygen_saturation        integer,
  blood_glucose            numeric(5,2),
  weight                   numeric(5,2),
  pain_score               integer check (pain_score between 0 and 10),
  notes                    text,
  created_at               timestamptz default now()
);

-- RISK ASSESSMENTS
create table if not exists risk_assessments (
  id                           uuid primary key default uuid_generate_v4(),
  client_id                    uuid references clients(id) on delete cascade,
  assessment_date              date not null,
  assessed_by                  text,
  fall_risk                    text default 'Low',  -- Low, Medium, High
  pressure_injury_risk         text default 'Low',
  skin_integrity_notes         text,
  environmental_hazards        text,
  behaviour_support_needs      text,
  manual_handling_requirements text,
  equipment_required           text,
  next_review_date             date,
  status                       text default 'Current',  -- Current, Review Due, Superseded
  created_at                   timestamptz default now()
);

-- COMPLIANCE (per-carer document records)
create table if not exists compliance (
  id              uuid primary key default uuid_generate_v4(),
  carer_id        uuid references carers(id) on delete cascade,
  document_type   text not null,
  document_number text,
  issue_date      date,
  expiry_date     date,
  status          text default 'Valid',  -- Valid, Expiring Soon, Expired, Not Provided
  document_url    text,
  verified_by     text,
  verified_at     timestamptz,
  created_at      timestamptz default now(),
  updated_at      timestamptz default now()
);

-- MESSAGES
create table if not exists messages (
  id               uuid primary key default uuid_generate_v4(),
  from_email       text not null,
  from_role        text,
  to_email         text,
  to_role          text,
  subject          text,
  body             text not null,
  read             boolean default false,
  broadcast        boolean default false,
  broadcast_target text,
  client_id        uuid references clients(id) on delete set null,
  created_at       timestamptz default now()
);

-- NOTIFICATIONS
create table if not exists notifications (
  id               uuid primary key default uuid_generate_v4(),
  recipient_email  text,
  recipient_role   text,
  title            text not null,
  body             text,
  type             text default 'info',  -- info, warning, alert, success
  read             boolean default false,
  action_url       text,
  created_at       timestamptz default now()
);

-- CARE STORIES (happy moments for family portal)
create table if not exists care_stories (
  id         uuid primary key default uuid_generate_v4(),
  client_id  uuid references clients(id) on delete set null,
  carer_id   uuid references carers(id) on delete set null,
  shift_id   uuid references shifts(id) on delete set null,
  story_text text,
  photo_url  text,
  visibility text default 'family',  -- family, internal
  created_at timestamptz default now()
);

-- APP DATA (key-value store for portal settings / offline sync)
create table if not exists app_data (
  id         uuid primary key default uuid_generate_v4(),
  portal     text not null,
  key        text not null,
  value      jsonb,
  updated_at timestamptz default now(),
  unique(portal, key)
);

-- AUDIT LOG (immutable — no delete access granted)
create table if not exists audit_log (
  id          uuid primary key default uuid_generate_v4(),
  user_email  text,
  user_role   text,
  action      text not null,  -- view, create, update, delete, login, logout, export, approve, reject
  entity_type text,
  entity_id   text,
  details     jsonb,
  ip_address  text,
  created_at  timestamptz default now()
);

-- ============================================================
-- NEW TABLES (Upgrade Brief — Section 2.2)
-- ============================================================

-- LEGAL DOCUMENTS
create table if not exists legal_documents (
  id             uuid primary key default uuid_generate_v4(),
  client_id      uuid references clients(id) on delete set null,
  carer_id       uuid references carers(id) on delete set null,
  document_name  text,
  doc_type       text not null,
  -- service_agreement, consent_to_care, privacy_notice, consent_to_share,
  -- photo_consent, medication_authority, manual_handling, key_access,
  -- advance_care_directive, power_of_attorney,
  -- employment_contract, confidentiality_agreement, subcontractor_agreement
  status         text default 'draft',  -- draft, sent, signed, expired
  signed_at      timestamptz,
  signed_by      text,
  signature_data text,  -- base64 PNG image of signature
  version        integer default 1,
  effective_date date,
  pdf_url        text,
  created_at     timestamptz default now(),
  updated_at     timestamptz default now()
);

-- CONSENT RECORDS
create table if not exists consent_records (
  id           uuid primary key default uuid_generate_v4(),
  client_id    uuid references clients(id) on delete cascade,
  consent_type text not null,
  granted      boolean default false,
  granted_by   text,
  granted_at   timestamptz,
  expires_at   timestamptz,
  notes        text,
  created_at   timestamptz default now()
);

-- INSURANCE RECORDS
create table if not exists insurance_records (
  id               uuid primary key default uuid_generate_v4(),
  policy_type      text not null,
  -- public_liability, professional_indemnity, workcover, cyber,
  -- motor_vehicle, management_liability
  insurer          text,
  policy_number    text,
  cover_amount     numeric(15,2),
  start_date       date,
  expiry_date      date,
  certificate_url  text,
  created_at       timestamptz default now()
);

-- POLICIES (staff policies with acknowledgment tracking)
create table if not exists policies (
  id               uuid primary key default uuid_generate_v4(),
  title            text not null,
  version          text default '1.0',
  content          text,
  effective_date   date,
  review_date      date,
  acknowledgments  jsonb default '[]',  -- [{carer_id, acknowledged_at}]
  created_at       timestamptz default now(),
  updated_at       timestamptz default now()
);

-- OPEN DISCLOSURES (linked to incidents)
create table if not exists open_disclosures (
  id               uuid primary key default uuid_generate_v4(),
  incident_id      uuid references incidents(id) on delete set null,
  disclosed_to     text,
  disclosed_by     text,
  disclosed_at     timestamptz,
  what_happened    text,
  what_we_did      text,
  what_we_will_do  text,
  apology_given    boolean default false,
  family_response  text,
  follow_up_date   date,
  created_at       timestamptz default now()
);

-- DATA ACCESS LOG (privacy compliance — immutable)
create table if not exists data_access_log (
  id             uuid primary key default uuid_generate_v4(),
  user_email     text,
  user_role      text,
  action         text not null,  -- view, edit, delete, export
  resource_type  text,
  resource_id    text,
  ip_address     text,
  timestamp      timestamptz default now()
);

-- BREACH REGISTER (notifiable data breaches — NDB scheme)
create table if not exists breach_register (
  id                     uuid primary key default uuid_generate_v4(),
  discovered_at          timestamptz not null,
  description            text not null,
  data_affected          text,
  individuals_affected   integer,
  notified_oaic          boolean default false,
  notified_individuals   boolean default false,
  remediation_steps      text,
  resolved_at            timestamptz,
  created_at             timestamptz default now()
);

-- ENQUIRIES / CRM (leads pipeline)
create table if not exists enquiries (
  id                   uuid primary key default uuid_generate_v4(),
  name                 text not null,
  phone                text,
  email                text,
  source               text default 'Website',
  -- Website, Referral, Google, Word of Mouth, Social Media, Phone
  status               text default 'new',
  -- new, contacted, home_visit_booked, home_visit_done, quote_sent, signed, lost
  care_needs           text,
  client_location      text,
  weekly_hours_needed  numeric(5,2),
  notes                text,
  assigned_to          text,
  home_visit_date      date,
  quote_id             uuid,
  created_at           timestamptz default now(),
  updated_at           timestamptz default now()
);

-- QUOTES (generated from enquiries)
create table if not exists quotes (
  id            uuid primary key default uuid_generate_v4(),
  enquiry_id    uuid references enquiries(id) on delete set null,
  client_name   text not null,
  services      jsonb,  -- [{service_type, hours_per_week, rate_per_hour}]
  weekly_hours  numeric(5,2),
  weekly_rate   numeric(10,2),
  total_weekly  numeric(10,2),
  valid_until   date,
  status        text default 'draft',  -- draft, sent, accepted, declined
  pdf_url       text,
  created_at    timestamptz default now()
);

-- CARER TRAINING MODULES
create table if not exists carer_training (
  id              uuid primary key default uuid_generate_v4(),
  carer_id        uuid references carers(id) on delete cascade,
  module_name     text not null,
  module_type     text default 'Mandatory',  -- Mandatory, Recommended, Optional
  status          text default 'Not Started', -- Not Started, In Progress, Completed
  completed_at    timestamptz,
  certificate_url text,
  next_due        date,
  created_at      timestamptz default now()
);

-- FAMILY FEEDBACK (ratings + comments per visit)
create table if not exists family_feedback (
  id               uuid primary key default uuid_generate_v4(),
  client_id        uuid references clients(id) on delete set null,
  carer_id         uuid references carers(id) on delete set null,
  shift_id         uuid references shifts(id) on delete set null,
  rating           integer not null check (rating between 1 and 5),
  comment          text,
  submitted_at     timestamptz default now(),
  visible_to_carer boolean default true
);

-- VISIT SUMMARIES (auto-generated after each shift)
create table if not exists visit_summaries (
  id              uuid primary key default uuid_generate_v4(),
  shift_id        uuid references shifts(id) on delete set null,
  client_id       uuid references clients(id) on delete set null,
  carer_id        uuid references carers(id) on delete set null,
  summary_text    text,
  sent_to_family  boolean default false,
  sent_at         timestamptz,
  generated_at    timestamptz default now()
);

-- CARER MATCHING PROFILES
create table if not exists carer_matching_profiles (
  id                    uuid primary key default uuid_generate_v4(),
  carer_id              uuid references carers(id) on delete cascade unique,
  languages             text[] default '{}',
  personality_tags      text[] default '{}',
  specialisations       text[] default '{}',
  preferred_suburbs     text[] default '{}',
  max_travel_km         integer default 20,
  preferred_shift_times jsonb,   -- {morning: bool, afternoon: bool, evening: bool, overnight: bool}
  physical_capability   text,
  interests             text[] default '{}',
  updated_at            timestamptz default now()
);

-- CLIENT MATCHING PREFERENCES
create table if not exists client_matching_preferences (
  id                       uuid primary key default uuid_generate_v4(),
  client_id                uuid references clients(id) on delete cascade unique,
  preferred_languages      text[] default '{}',
  preferred_gender         text,
  personality_preferences  text[] default '{}',
  interests                text[] default '{}',
  special_requirements     text,
  no_match_carers          uuid[] default '{}',  -- carer IDs to exclude from matching
  updated_at               timestamptz default now()
);

-- GOOGLE REVIEW PROMPTS
create table if not exists google_review_prompts (
  id               uuid primary key default uuid_generate_v4(),
  client_id        uuid references clients(id) on delete set null,
  family_email     text,
  prompted_at      timestamptz default now(),
  review_submitted boolean default false,
  review_url       text
);

-- OWNER METRICS CACHE (pre-calculated KPIs for dashboard)
create table if not exists owner_metrics_cache (
  id             uuid primary key default uuid_generate_v4(),
  metric_name    text not null,
  metric_value   numeric,
  metric_text    text,
  period         text,
  calculated_at  timestamptz default now(),
  unique(metric_name, period)
);

-- ============================================================
-- PERFORMANCE INDEXES
-- ============================================================

create index if not exists idx_shifts_date            on shifts(scheduled_start);
create index if not exists idx_shifts_client          on shifts(client_id);
create index if not exists idx_shifts_carer           on shifts(carer_id);
create index if not exists idx_shifts_status          on shifts(status);
create index if not exists idx_timesheets_carer        on timesheets(carer_id);
create index if not exists idx_timesheets_status       on timesheets(status);
create index if not exists idx_invoices_client         on invoices(client_id);
create index if not exists idx_invoices_status         on invoices(status);
create index if not exists idx_incidents_client        on incidents(client_id);
create index if not exists idx_incidents_carer         on incidents(carer_id);
create index if not exists idx_audit_log_created       on audit_log(created_at desc);
create index if not exists idx_data_access_log_user    on data_access_log(user_email);
create index if not exists idx_notif_recipient         on notifications(recipient_email, read);
create index if not exists idx_enquiries_status        on enquiries(status);
create index if not exists idx_family_feedback_carer   on family_feedback(carer_id);
create index if not exists idx_family_feedback_client  on family_feedback(client_id);
create index if not exists idx_legal_docs_client       on legal_documents(client_id);
create index if not exists idx_legal_docs_carer        on legal_documents(carer_id);
create index if not exists idx_medications_client      on medications(client_id);
create index if not exists idx_vitals_client           on vitals(client_id);
create index if not exists idx_shift_notes_shift       on shift_notes(shift_id);
create index if not exists idx_compliance_carer        on compliance(carer_id);
create index if not exists idx_risk_assessments_client on risk_assessments(client_id);
create index if not exists idx_consent_records_client  on consent_records(client_id);
create index if not exists idx_carer_training_carer    on carer_training(carer_id);
create index if not exists idx_visit_summaries_shift   on visit_summaries(shift_id);
create index if not exists idx_care_stories_client     on care_stories(client_id);
create index if not exists idx_messages_to_email       on messages(to_email, read);
create index if not exists idx_referrals_status        on referrals(status);
create index if not exists idx_service_requests_status on service_requests(status);
create index if not exists idx_complaints_status       on complaints(status);

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================

-- Enable RLS on all tables
alter table clients                  enable row level security;
alter table carers                   enable row level security;
alter table shifts                   enable row level security;
alter table timesheets               enable row level security;
alter table shift_notes              enable row level security;
alter table service_requests         enable row level security;
alter table referrals                enable row level security;
alter table invoices                 enable row level security;
alter table incidents                enable row level security;
alter table complaints               enable row level security;
alter table medications              enable row level security;
alter table medication_admin_log     enable row level security;
alter table vitals                   enable row level security;
alter table risk_assessments         enable row level security;
alter table compliance               enable row level security;
alter table messages                 enable row level security;
alter table notifications            enable row level security;
alter table care_stories             enable row level security;
alter table app_data                 enable row level security;
alter table audit_log                enable row level security;
alter table legal_documents          enable row level security;
alter table consent_records          enable row level security;
alter table insurance_records        enable row level security;
alter table policies                 enable row level security;
alter table open_disclosures         enable row level security;
alter table data_access_log          enable row level security;
alter table breach_register          enable row level security;
alter table enquiries                enable row level security;
alter table quotes                   enable row level security;
alter table carer_training           enable row level security;
alter table family_feedback          enable row level security;
alter table visit_summaries          enable row level security;
alter table carer_matching_profiles  enable row level security;
alter table client_matching_preferences enable row level security;
alter table google_review_prompts    enable row level security;
alter table owner_metrics_cache      enable row level security;

-- ============================================================
-- RLS HELPER: role from JWT metadata
-- Usage: (auth.jwt() ->> 'role') returns 'admin'|'owner'|'carer'|'family'|'referral_partner'
-- ============================================================

-- ADMIN + OWNER: full access to everything
-- Applied using a reusable pattern on each table

-- ── CLIENTS ──
create policy "admin_owner_all_clients" on clients
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_assigned_clients" on clients
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and id in (
      select client_id from shifts
      where carer_id::text = (auth.jwt() ->> 'carer_id')
    )
  );

create policy "family_read_own_client" on clients
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and id::text = (auth.jwt() ->> 'client_id')
  );

-- ── CARERS ──
create policy "admin_owner_all_carers" on carers
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_own_profile" on carers
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "carer_update_own_profile" on carers
  for update using (
    (auth.jwt() ->> 'role') = 'carer'
    and id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "family_read_assigned_carers" on carers
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and id in (
      select carer_id from shifts
      where client_id::text = (auth.jwt() ->> 'client_id')
    )
  );

-- ── SHIFTS ──
create policy "admin_owner_all_shifts" on shifts
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_own_shifts" on shifts
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "carer_update_own_shifts" on shifts
  for update using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "family_read_own_shifts" on shifts
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

-- ── TIMESHEETS ──
create policy "admin_owner_all_timesheets" on timesheets
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_timesheets" on timesheets
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

-- ── SHIFT NOTES ──
create policy "admin_owner_all_notes" on shift_notes
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_notes" on shift_notes
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "family_read_own_notes" on shift_notes
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

-- ── INCIDENTS ──
create policy "admin_owner_all_incidents" on incidents
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_incidents" on incidents
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

-- ── SERVICE REQUESTS ──
create policy "admin_owner_all_service_requests" on service_requests
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "family_insert_service_request" on service_requests
  for insert with check ((auth.jwt() ->> 'role') = 'family');

-- ── REFERRALS ──
create policy "admin_owner_all_referrals" on referrals
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "referral_partner_own_referrals" on referrals
  for all using (
    (auth.jwt() ->> 'role') = 'referral_partner'
    and partner_email = auth.email()
  )
  with check (
    (auth.jwt() ->> 'role') = 'referral_partner'
    and partner_email = auth.email()
  );

-- ── INVOICES ──
create policy "admin_owner_all_invoices" on invoices
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "family_read_own_invoices" on invoices
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

-- ── NOTIFICATIONS ──
create policy "admin_owner_all_notifications" on notifications
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "user_own_notifications" on notifications
  for all using (recipient_email = auth.email())
  with check (recipient_email = auth.email());

-- ── MESSAGES ──
create policy "admin_owner_all_messages" on messages
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "user_own_messages" on messages
  for select using (
    to_email = auth.email()
    or from_email = auth.email()
    or broadcast = true
  );

create policy "user_insert_messages" on messages
  for insert with check (from_email = auth.email());

-- ── FAMILY FEEDBACK ──
create policy "admin_owner_all_feedback" on family_feedback
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "family_own_feedback" on family_feedback
  for all using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

create policy "carer_read_own_feedback" on family_feedback
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
    and visible_to_carer = true
  );

-- ── LEGAL DOCUMENTS ──
create policy "admin_owner_all_legal_docs" on legal_documents
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "family_read_own_legal_docs" on legal_documents
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

create policy "carer_read_own_legal_docs" on legal_documents
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

-- ── COMPLIANCE ──
create policy "admin_owner_all_compliance" on compliance
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_own_compliance" on compliance
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

-- ── CARER TRAINING ──
create policy "admin_owner_all_training" on carer_training
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_training" on carer_training
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

-- ── VITALS ──
create policy "admin_owner_all_vitals" on vitals
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_vitals" on vitals
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "family_read_own_vitals" on vitals
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

-- ── MEDICATIONS ──
create policy "admin_owner_all_medications" on medications
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_assigned_medications" on medications
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and client_id in (
      select client_id from shifts
      where carer_id::text = (auth.jwt() ->> 'carer_id')
    )
  );

create policy "family_read_own_medications" on medications
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

-- ── ADMIN-ONLY: sensitive tables (no carer/family access) ──
create policy "admin_owner_audit_log" on audit_log
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_data_access_log" on data_access_log
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_breach_register" on breach_register
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_insurance_records" on insurance_records
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_enquiries" on enquiries
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_quotes" on quotes
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_owner_metrics" on owner_metrics_cache
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_policies" on policies
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_policies" on policies
  for select using ((auth.jwt() ->> 'role') = 'carer');

create policy "admin_owner_open_disclosures" on open_disclosures
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_app_data" on app_data
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_risk_assessments" on risk_assessments
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_read_risk_assessments" on risk_assessments
  for select using (
    (auth.jwt() ->> 'role') = 'carer'
    and client_id in (
      select client_id from shifts
      where carer_id::text = (auth.jwt() ->> 'carer_id')
    )
  );

create policy "admin_owner_consent_records" on consent_records
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_matching_profiles" on carer_matching_profiles
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_matching_profile" on carer_matching_profiles
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

create policy "admin_owner_client_matching" on client_matching_preferences
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_google_review_prompts" on google_review_prompts
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_visit_summaries" on visit_summaries
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "family_read_own_visit_summaries" on visit_summaries
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
  );

create policy "admin_owner_care_stories" on care_stories
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "family_read_own_care_stories" on care_stories
  for select using (
    (auth.jwt() ->> 'role') = 'family'
    and client_id::text = (auth.jwt() ->> 'client_id')
    and visibility = 'family'
  );

create policy "admin_owner_complaints" on complaints
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "admin_owner_med_admin_log" on medication_admin_log
  for all using ((auth.jwt() ->> 'role') in ('admin','owner'))
  with check ((auth.jwt() ->> 'role') in ('admin','owner'));

create policy "carer_own_med_admin_log" on medication_admin_log
  for all using (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  )
  with check (
    (auth.jwt() ->> 'role') = 'carer'
    and carer_id::text = (auth.jwt() ->> 'carer_id')
  );

-- ============================================================
-- FUNCTIONS & TRIGGERS
-- ============================================================

-- Auto-update updated_at on record change
create or replace function update_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

create or replace trigger trg_clients_updated
  before update on clients
  for each row execute function update_updated_at();

create or replace trigger trg_carers_updated
  before update on carers
  for each row execute function update_updated_at();

create or replace trigger trg_shifts_updated
  before update on shifts
  for each row execute function update_updated_at();

create or replace trigger trg_invoices_updated
  before update on invoices
  for each row execute function update_updated_at();

create or replace trigger trg_incidents_updated
  before update on incidents
  for each row execute function update_updated_at();

create or replace trigger trg_complaints_updated
  before update on complaints
  for each row execute function update_updated_at();

create or replace trigger trg_service_requests_updated
  before update on service_requests
  for each row execute function update_updated_at();

create or replace trigger trg_enquiries_updated
  before update on enquiries
  for each row execute function update_updated_at();

create or replace trigger trg_legal_documents_updated
  before update on legal_documents
  for each row execute function update_updated_at();

create or replace trigger trg_compliance_updated
  before update on compliance
  for each row execute function update_updated_at();

-- Auto-block carer when mandatory certification expires
create or replace function check_carer_cert_expiry()
returns trigger as $$
begin
  -- Check if any mandatory cert is expired
  if (
    (new.police_check_expiry is not null and new.police_check_expiry < current_date) or
    (new.first_aid_expiry is not null and new.first_aid_expiry < current_date) or
    (new.cpr_expiry is not null and new.cpr_expiry < current_date) or
    (new.wwcc_expiry is not null and new.wwcc_expiry < current_date) or
    (new.ndis_screening_expiry is not null and new.ndis_screening_expiry < current_date) or
    (new.visa_expiry is not null and new.visa_expiry < current_date)
  ) then
    new.blocked = true;
    if new.block_reason is null then
      new.block_reason = 'Mandatory certification expired — review required before rostering';
    end if;
  end if;
  return new;
end;
$$ language plpgsql;

create or replace trigger trg_carer_cert_check
  before insert or update on carers
  for each row execute function check_carer_cert_expiry();

-- ============================================================
-- VIEWS (for reporting)
-- ============================================================

-- Active clients summary
create or replace view v_active_clients as
  select
    c.id,
    c.full_name,
    c.suburb,
    c.funding_type,
    c.status,
    c.weekly_hours,
    c.weekly_rate,
    c.risk_score,
    c.joined_date,
    count(distinct s.id) filter (where s.scheduled_start >= current_date - interval '30 days') as shifts_last_30d,
    max(s.scheduled_start) as last_shift_date
  from clients c
  left join shifts s on s.client_id = c.id
  where c.status = 'active'
  group by c.id;

-- Carer compliance summary (shows days until expiry)
create or replace view v_carer_compliance_status as
  select
    c.id,
    c.full_name,
    c.status,
    c.blocked,
    c.police_check_expiry,
    (c.police_check_expiry - current_date) as police_check_days_left,
    c.wwcc_expiry,
    (c.wwcc_expiry - current_date) as wwcc_days_left,
    c.ndis_screening_expiry,
    (c.ndis_screening_expiry - current_date) as ndis_days_left,
    c.first_aid_expiry,
    (c.first_aid_expiry - current_date) as first_aid_days_left,
    c.cpr_expiry,
    (c.cpr_expiry - current_date) as cpr_days_left,
    c.visa_expiry,
    (c.visa_expiry - current_date) as visa_days_left
  from carers c;

-- Weekly revenue summary
create or replace view v_weekly_revenue as
  select
    date_trunc('week', i.invoice_date)::date as week_start,
    count(*)                                  as invoice_count,
    sum(i.total_amount)                       as total_billed,
    sum(case when i.status = 'paid' then i.total_amount else 0 end) as total_paid,
    sum(case when i.status in ('sent','overdue') then i.total_amount else 0 end) as total_outstanding
  from invoices i
  group by date_trunc('week', i.invoice_date)
  order by week_start desc;

-- Outstanding invoices with aging
create or replace view v_invoice_aging as
  select
    i.id,
    i.invoice_number,
    cl.full_name as client_name,
    i.invoice_date,
    i.due_date,
    i.total_amount,
    i.status,
    (current_date - i.due_date) as days_overdue,
    case
      when i.due_date >= current_date then 'Current'
      when (current_date - i.due_date) <= 7 then '1-7 days'
      when (current_date - i.due_date) <= 14 then '8-14 days'
      when (current_date - i.due_date) <= 30 then '15-30 days'
      else '30+ days'
    end as aging_bucket
  from invoices i
  left join clients cl on cl.id = i.client_id
  where i.status in ('sent','overdue')
  order by i.due_date asc;

-- ============================================================
-- ADDITIONAL TABLES (payments, referral_partners, care_plans)
-- ============================================================

create table if not exists payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid references invoices(id) on delete set null,
  client_id uuid references clients(id) on delete set null,
  payment_date date not null default current_date,
  amount numeric(10,2) not null check (amount > 0),
  payment_method text,
  reference text,
  stripe_payment_id text,
  status text not null default 'pending' check (status in ('pending','completed','failed','refunded')),
  created_at timestamptz not null default now()
);

alter table payments enable row level security;

create policy "Authenticated users manage payments"
  on payments for all
  to authenticated
  using (true)
  with check (true);

create index if not exists idx_payments_invoice_id on payments(invoice_id);
create index if not exists idx_payments_status on payments(status);

create table if not exists referral_partners (
  id uuid primary key default gen_random_uuid(),
  organisation_name text not null,
  contact_name text,
  email text,
  phone text,
  partner_type text,
  status text not null default 'active' check (status in ('active','inactive','pending')),
  referral_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table referral_partners enable row level security;

create policy "Authenticated users manage referral_partners"
  on referral_partners for all
  to authenticated
  using (true)
  with check (true);

create index if not exists idx_referral_partners_status on referral_partners(status);

create table if not exists referral_leads (
  id uuid primary key default gen_random_uuid(),
  referral_partner_id uuid references referral_partners(id) on delete set null,
  prospect_name text not null,
  phone text,
  email text,
  care_needs text,
  status text not null default 'new' check (status in ('new','contacted','converted','lost')),
  converted_client_id uuid references clients(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table referral_leads enable row level security;
create policy "Authenticated users manage referral_leads"
  on referral_leads for all to authenticated using (true) with check (true);
create index if not exists idx_referral_leads_status on referral_leads(status);

create table if not exists care_plans (
  id uuid primary key default gen_random_uuid(),
  client_id uuid references clients(id) on delete cascade,
  created_by uuid,
  goals text,
  services jsonb,
  review_date date,
  status text not null default 'active' check (status in ('active','archived','draft')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table care_plans enable row level security;

create policy "Authenticated users manage care_plans"
  on care_plans for all
  to authenticated
  using (true)
  with check (true);

create index if not exists idx_care_plans_client_id on care_plans(client_id);
create index if not exists idx_care_plans_status on care_plans(status);

-- REFERRAL CLIENT UPDATES (status updates sent to referral partners)
create table if not exists referral_client_updates (
  id          uuid primary key default gen_random_uuid(),
  referral_id uuid references referrals(id) on delete cascade,
  partner_id  uuid,  -- auth user id of the referral partner
  update_type text,  -- 'contacted', 'assessment', 'accepted', 'active', 'declined'
  message     text,
  sent_at     timestamptz default now(),
  created_at  timestamptz default now()
);
alter table referral_client_updates enable row level security;
create policy "Partners see their own updates"
  on referral_client_updates for select
  to authenticated
  using (partner_id = auth.uid());
create policy "Admins manage referral updates"
  on referral_client_updates for all
  to authenticated
  using (exists (select 1 from auth.users where id = auth.uid() and raw_user_meta_data->>'role' = 'admin'));

-- ============================================================
-- NOTES FOR DEPLOYMENT
-- ============================================================
-- 1. Run this entire script in Supabase SQL Editor
-- 2. After running, go to Authentication > Providers and enable Email auth
-- 3. In Authentication > URL Configuration, set your Netlify site URL
-- 4. Create the first admin user via Supabase Auth dashboard
--    Set user metadata: { "role": "admin" }
-- 5. The anon key (in portal HTML files) allows authenticated users to
--    access data scoped by RLS policies above
-- 6. The service_role key (never in HTML) is used only in Netlify Functions
-- 7. All portals use supabase.auth.signInWithPassword() for login
-- ============================================================
