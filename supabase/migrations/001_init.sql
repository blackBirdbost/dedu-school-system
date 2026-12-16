-- Dedu Secondary School v3.0 - Core Schema, RLS, Storage & Atomic Approval RPC

create extension if not exists "pgcrypto";

-- 1. Enums
do $$ begin
  create type public.app_role as enum ('student', 'teacher', 'director');
exception when duplicate_object then null;
end $$;

do $$ begin
  create type public.stream_track as enum ('none', 'social_science', 'natural_science');
exception when duplicate_object then null;
end $$;

do $$ begin
  create type public.eligibility_status as enum (
    'pending_verification',
    'eligible',
    'not_eligible',
    'awaiting_director_approval',
    'approved_enrolled',
    'rejected'
  );
exception when duplicate_object then null;
end $$;

do $$ begin
  create type public.mark_status as enum ('draft', 'submitted', 'returned', 'approved', 'published');
exception when duplicate_object then null;
end $$;

-- 2. School Settings & Profiles
create table if not exists public.school_settings (
  id uuid primary key default gen_random_uuid(),
  school_name text not null default 'Dedu Secondary School',
  greeting_text text not null default 'Baga Nagaan Gara Galmee Barattootaa Daduutti Nagaan Dhuftan!',
  require_mother_name boolean not null default true,
  require_phone boolean not null default true,
  require_email boolean not null default false,
  phone_regex text not null default '^(\+251|0)9[0-9]{8}$',
  max_photo_bytes integer not null default 2097152 check (max_photo_bytes > 0),
  min_subject_pass_mark numeric(6,2) not null default 50.00 check (min_subject_pass_mark >= 0),
  min_overall_average numeric(6,2) not null default 50.00 check (min_overall_average >= 0),
  name_sort_order text not null default 'asc' check (name_sort_order in ('asc', 'desc')),
  school_rank_stream_mode text not null default 'within_stream' check (school_rank_stream_mode in ('within_stream', 'school_wide')),
  updated_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'student',
  full_name text not null check (length(trim(full_name)) >= 2),
  phone text,
  email text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 3. Academic Calendar, Grades, Sections & Subjects
create table if not exists public.academic_years (
  id uuid primary key default gen_random_uuid(),
  label text not null unique,
  start_date date not null,
  end_date date not null,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  check (end_date > start_date)
);

create table if not exists public.grades (
  id smallint primary key check (id between 9 and 12),
  name text not null unique,
  requires_stream boolean not null default false,
  next_grade_id smallint references public.grades(id)
);

create table if not exists public.sections (
  id uuid primary key default gen_random_uuid(),
  academic_year_id uuid not null references public.academic_years(id) on delete cascade,
  grade_id smallint not null references public.grades(id),
  code text not null check (code ~ '^[A-Z]$'),
  capacity integer not null default 45 check (capacity > 0),
  is_active boolean not null default true,
  unique (academic_year_id, grade_id, code)
);

create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  grade_id smallint not null references public.grades(id),
  stream public.stream_track not null default 'none',
  is_active boolean not null default true
);

-- 4. Students, Photos & Permanent ID Sequence
create sequence if not exists public.student_id_seq start with 1 increment by 1;

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references auth.users(id) on delete set null,
  student_code text not null unique,
  first_name text not null check (length(trim(first_name)) >= 1),
  last_name text not null check (length(trim(last_name)) >= 1),
  mother_full_name text,
  gender text not null check (length(trim(gender)) >= 1),
  phone text,
  email text,
  admission_year_id uuid not null references public.academic_years(id),
  created_at timestamptz not null default now()
);

create table if not exists public.student_photos (
  id uuid primary key default gen_random_uuid(),
  student_id uuid references public.students(id) on delete cascade,
  storage_path text not null unique,
  mime_type text not null check (mime_type in ('image/jpeg', 'image/png', 'image/webp')),
  file_size_bytes integer not null check (file_size_bytes > 0),
  uploaded_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

-- 5. Applications, Eligibility Checks, Enrollments & Promotions
create table if not exists public.applications (
  id uuid primary key default gen_random_uuid(),
  applicant_user_id uuid references auth.users(id) on delete set null,
  academic_year_id uuid not null references public.academic_years(id),
  first_name text not null check (length(trim(first_name)) >= 1),
  last_name text not null check (length(trim(last_name)) >= 1),
  mother_full_name text,
  gender text not null,
  phone text,
  email text,
  photo_storage_path text,
  previous_grade_id smallint references public.grades(id),
  requested_grade_id smallint not null references public.grades(id),
  preferred_section_id uuid references public.sections(id),
  requested_stream public.stream_track not null default 'none',
  status public.eligibility_status not null default 'pending_verification',
  duplicate_flagged boolean not null default false,
  exception_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.eligibility_checks (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications(id) on delete cascade,
  status public.eligibility_status not null,
  decision_reason text not null,
  matched_student_id uuid references public.students(id),
  checked_by uuid references auth.users(id),
  checked_at timestamptz not null default now()
);

create table if not exists public.enrollments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  academic_year_id uuid not null references public.academic_years(id),
  grade_id smallint not null references public.grades(id),
  section_id uuid not null references public.sections(id),
  stream public.stream_track not null default 'none',
  status text not null default 'enrolled' check (status in ('enrolled', 'promoted', 'repeated', 'transferred', 'completed')),
  created_at timestamptz not null default now(),
  unique (student_id, academic_year_id)
);

create table if not exists public.promotion_records (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null unique references public.enrollments(id) on delete cascade,
  overall_average numeric(6,2),
  outcome text not null check (outcome in ('promoted', 'retained', 'conditional', 'graduated')),
  justification text,
  decided_by uuid references auth.users(id),
  decided_at timestamptz not null default now()
);

-- 6. Teachers, Assignments, Assessments, Marks, Results, Reports & Audit Logs
create table if not exists public.teachers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  staff_code text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.teacher_assignments (
  id uuid primary key default gen_random_uuid(),
  teacher_id uuid not null references public.teachers(id) on delete cascade,
  academic_year_id uuid not null references public.academic_years(id),
  grade_id smallint not null references public.grades(id),
  section_id uuid not null references public.sections(id),
  subject_id uuid not null references public.subjects(id),
  unique (teacher_id, academic_year_id, grade_id, section_id, subject_id)
);

create table if not exists public.assessments (
  id uuid primary key default gen_random_uuid(),
  teacher_assignment_id uuid not null references public.teacher_assignments(id) on delete cascade,
  title text not null,
  category text not null check (category in ('quiz_1', 'quiz_2', 'quiz_3', 'mid_exam', 'final_exam', 'assignment', 'practical', 'project')),
  max_mark numeric(6,2) not null check (max_mark > 0),
  weight_percent numeric(5,2) not null check (weight_percent > 0 and weight_percent <= 100),
  term_label text not null default 'Term 1',
  created_at timestamptz not null default now()
);

create table if not exists public.student_marks (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references public.assessments(id) on delete cascade,
  enrollment_id uuid not null references public.enrollments(id) on delete cascade,
  mark numeric(6,2) not null,
  status public.mark_status not null default 'draft',
  entered_by uuid references auth.users(id),
  approved_by uuid references auth.users(id),
  updated_at timestamptz not null default now(),
  unique (assessment_id, enrollment_id)
);

create table if not exists public.academic_results (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments(id) on delete cascade,
  subject_id uuid not null references public.subjects(id),
  term_label text not null default 'Term 1',
  weighted_score numeric(6,2) not null default 0,
  is_approved boolean not null default false,
  section_rank integer check (section_rank is null or section_rank >= 1),
  grade_rank integer check (grade_rank is null or grade_rank >= 1),
  school_rank integer check (school_rank is null or school_rank >= 1),
  computed_at timestamptz not null default now(),
  unique (enrollment_id, subject_id, term_label)
);

create table if not exists public.report_cards (
  id uuid primary key default gen_random_uuid(),
  enrollment_id uuid not null references public.enrollments(id) on delete cascade,
  term_label text not null default 'Term 1',
  storage_path text not null,
  document_hash text not null,
  issued_by uuid references auth.users(id),
  issued_at timestamptz not null default now(),
  unique (enrollment_id, term_label)
);

create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid references auth.users(id),
  action_type text not null,
  target_table text not null,
  target_id text not null,
  reason text,
  old_values jsonb,
  new_values jsonb,
  created_at timestamptz not null default now()
);

-- Enforce 0 <= mark <= max_mark against parent assessment
create or replace function public.enforce_mark_bounds()
returns trigger
language plpgsql
as $$
declare
  v_max_mark numeric(6,2);
begin
  select max_mark into v_max_mark
  from public.assessments
  where id = new.assessment_id;

  if v_max_mark is null then
    raise exception 'Assessment % not found', new.assessment_id;
  end if;

  if new.mark < 0 or new.mark > v_max_mark then
    raise exception 'Mark % must be between 0 and %', new.mark, v_max_mark;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_enforce_mark_bounds on public.student_marks;
create trigger trg_enforce_mark_bounds
before insert or update on public.student_marks
for each row execute function public.enforce_mark_bounds();

-- Atomic Student Application Approval RPC
create or replace function public.approve_student_application(
  p_application_id uuid,
  p_section_id uuid,
  p_stream public.stream_track default 'none',
  p_reason text default 'Approved by Director'
)
returns table (
  student_id uuid,
  student_code text,
  enrollment_id uuid
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role public.app_role;
  v_app public.applications%rowtype;
  v_student_id uuid;
  v_student_code text;
  v_enrollment_id uuid;
  v_seq_num bigint;
  v_year_label text;
begin
  select role into v_role from public.profiles where id = auth.uid();
  if v_role is distinct from 'director' then
    raise exception 'Only Director can approve applications';
  end if;

  select * into v_app from public.applications where id = p_application_id for update;
  if not found then
    raise exception 'Application % not found', p_application_id;
  end if;

  select extract(year from start_date)::text into v_year_label
  from public.academic_years where id = v_app.academic_year_id;

  select id, student_code into v_student_id, v_student_code
  from public.students
  where (v_app.applicant_user_id is not null and user_id = v_app.applicant_user_id)
     or (
       lower(trim(first_name)) = lower(trim(v_app.first_name))
       and lower(trim(last_name)) = lower(trim(v_app.last_name))
       and coalesce(lower(trim(mother_full_name)), '') = coalesce(lower(trim(v_app.mother_full_name)), '')
     )
  limit 1;

  if v_student_id is null then
    v_seq_num := nextval('public.student_id_seq');
    v_student_code := format('DEDU-%s-%s', coalesce(v_year_label, '2026'), lpad(v_seq_num::text, 4, '0'));

    insert into public.students (
      user_id, student_code, first_name, last_name, mother_full_name,
      gender, phone, email, admission_year_id
    ) values (
      v_app.applicant_user_id, v_student_code, trim(v_app.first_name), trim(v_app.last_name),
      v_app.mother_full_name, v_app.gender, v_app.phone, v_app.email, v_app.academic_year_id
    ) returning id into v_student_id;

    if v_app.photo_storage_path is not null then
      insert into public.student_photos (
        student_id, storage_path, mime_type, file_size_bytes, uploaded_by
      ) values (
        v_student_id, v_app.photo_storage_path, 'image/jpeg', 1, auth.uid()
      ) on conflict (storage_path) do nothing;
    end if;
  end if;

  insert into public.enrollments (
    student_id, academic_year_id, grade_id, section_id, stream, status
  ) values (
    v_student_id, v_app.academic_year_id, v_app.requested_grade_id, p_section_id, p_stream, 'enrolled'
  ) returning id into v_enrollment_id;

  update public.applications
  set status = 'approved_enrolled',
      preferred_section_id = p_section_id,
      requested_stream = p_stream,
      updated_at = now()
  where id = p_application_id;

  insert into public.eligibility_checks (
    application_id, status, decision_reason, matched_student_id, checked_by
  ) values (
    p_application_id, 'approved_enrolled', p_reason, v_student_id, auth.uid()
  );

  insert into public.audit_logs (
    actor_user_id, action_type, target_table, target_id, reason, new_values
  ) values (
    auth.uid(),
    'APPROVE_APPLICATION',
    'enrollments',
    v_enrollment_id::text,
    p_reason,
    jsonb_build_object('student_id', v_student_id, 'student_code', v_student_code, 'application_id', p_application_id)
  );

  return query select v_student_id, v_student_code, v_enrollment_id;
end;
$$;

-- 7. Row Level Security (RLS)
alter table public.school_settings enable row level security;
alter table public.profiles enable row level security;
alter table public.academic_years enable row level security;
alter table public.grades enable row level security;
alter table public.sections enable row level security;
alter table public.subjects enable row level security;
alter table public.students enable row level security;
alter table public.student_photos enable row level security;
alter table public.applications enable row level security;
alter table public.eligibility_checks enable row level security;
alter table public.enrollments enable row level security;
alter table public.promotion_records enable row level security;
alter table public.teachers enable row level security;
alter table public.teacher_assignments enable row level security;
alter table public.assessments enable row level security;
alter table public.student_marks enable row level security;
alter table public.academic_results enable row level security;
alter table public.report_cards enable row level security;
alter table public.audit_logs enable row level security;

create or replace function public.current_user_role()
returns public.app_role
language sql
stable
security definer
set search_path = public
as $$
  select role from public.profiles where id = auth.uid();
$$;

-- Catalog & settings readable by authenticated users, writable only by director
drop policy if exists "settings_read" on public.school_settings;
create policy "settings_read" on public.school_settings for select to authenticated using (true);

drop policy if exists "settings_director_write" on public.school_settings;
create policy "settings_director_write" on public.school_settings for all to authenticated
using (public.current_user_role() = 'director') with check (public.current_user_role() = 'director');

drop policy if exists "catalog_read" on public.academic_years;
create policy "catalog_read" on public.academic_years for select to authenticated using (true);
drop policy if exists "catalog_read_grades" on public.grades;
create policy "catalog_read_grades" on public.grades for select to authenticated using (true);
drop policy if exists "catalog_read_sections" on public.sections;
create policy "catalog_read_sections" on public.sections for select to authenticated using (true);
drop policy if exists "catalog_read_subjects" on public.subjects;
create policy "catalog_read_subjects" on public.subjects for select to authenticated using (true);

drop policy if exists "director_manage_years" on public.academic_years;
create policy "director_manage_years" on public.academic_years for all to authenticated
using (public.current_user_role() = 'director') with check (public.current_user_role() = 'director');

drop policy if exists "director_manage_sections" on public.sections;
create policy "director_manage_sections" on public.sections for all to authenticated
using (public.current_user_role() = 'director') with check (public.current_user_role() = 'director');

drop policy if exists "director_manage_subjects" on public.subjects;
create policy "director_manage_subjects" on public.subjects for all to authenticated
using (public.current_user_role() = 'director') with check (public.current_user_role() = 'director');

-- Profiles: own profile or director
drop policy if exists "profiles_select" on public.profiles;
create policy "profiles_select" on public.profiles for select to authenticated
using (id = auth.uid() or public.current_user_role() = 'director');

drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles for update to authenticated
using (id = auth.uid() or public.current_user_role() = 'director')
with check (id = auth.uid() or public.current_user_role() = 'director');

-- Students: own record or director
drop policy if exists "students_select" on public.students;
create policy "students_select" on public.students for select to authenticated
using (user_id = auth.uid() or public.current_user_role() = 'director');

drop policy if exists "students_director_all" on public.students;
create policy "students_director_all" on public.students for all to authenticated
using (public.current_user_role() = 'director') with check (public.current_user_role() = 'director');

-- Applications: applicant owns or director manages
drop policy if exists "applications_insert" on public.applications;
create policy "applications_insert" on public.applications for insert to authenticated
with check (applicant_user_id = auth.uid() or public.current_user_role() = 'director');

drop policy if exists "applications_select" on public.applications;
create policy "applications_select" on public.applications for select to authenticated
using (applicant_user_id = auth.uid() or public.current_user_role() = 'director');

drop policy if exists "applications_director_update" on public.applications;
create policy "applications_director_update" on public.applications for update to authenticated
using (public.current_user_role() = 'director') with check (public.current_user_role() = 'director');

-- Enrollments & results: student sees own, teacher sees assigned sections, director sees all
drop policy if exists "enrollments_select" on public.enrollments;
create policy "enrollments_select" on public.enrollments for select to authenticated
using (
  public.current_user_role() = 'director'
  or exists (
    select 1 from public.students s where s.id = enrollments.student_id and s.user_id = auth.uid()
  )
  or exists (
    select 1 from public.teacher_assignments ta
    join public.teachers t on t.id = ta.teacher_id
    where t.user_id = auth.uid()
      and ta.academic_year_id = enrollments.academic_year_id
      and ta.grade_id = enrollments.grade_id
      and ta.section_id = enrollments.section_id
  )
);

-- Teacher assignments, assessments & marks: scoped by assignment or director
drop policy if exists "teacher_assignments_select" on public.teacher_assignments;
create policy "teacher_assignments_select" on public.teacher_assignments for select to authenticated
using (
  public.current_user_role() = 'director'
  or exists (select 1 from public.teachers t where t.id = teacher_assignments.teacher_id and t.user_id = auth.uid())
);

drop policy if exists "assessments_select" on public.assessments;
create policy "assessments_select" on public.assessments for select to authenticated
using (
  public.current_user_role() = 'director'
  or exists (
    select 1 from public.teacher_assignments ta
    join public.teachers t on t.id = ta.teacher_id
    where t.user_id = auth.uid() and ta.id = assessments.teacher_assignment_id
  )
);

drop policy if exists "assessments_teacher_insert" on public.assessments;
create policy "assessments_teacher_insert" on public.assessments for insert to authenticated
with check (
  public.current_user_role() = 'director'
  or exists (
    select 1 from public.teacher_assignments ta
    join public.teachers t on t.id = ta.teacher_id
    where t.user_id = auth.uid() and ta.id = assessments.teacher_assignment_id
  )
);

drop policy if exists "marks_select" on public.student_marks;
create policy "marks_select" on public.student_marks for select to authenticated
using (
  public.current_user_role() = 'director'
  or exists (
    select 1 from public.enrollments e
    join public.students s on s.id = e.student_id
    where e.id = student_marks.enrollment_id and s.user_id = auth.uid()
  )
  or exists (
    select 1 from public.assessments a
    join public.teacher_assignments ta on ta.id = a.teacher_assignment_id
    join public.teachers t on t.id = ta.teacher_id
    where a.id = student_marks.assessment_id and t.user_id = auth.uid()
  )
);

drop policy if exists "marks_teacher_write" on public.student_marks;
create policy "marks_teacher_write" on public.student_marks for insert to authenticated
with check (
  public.current_user_role() = 'director'
  or (
    status in ('draft', 'submitted')
    and exists (
      select 1 from public.assessments a
      join public.teacher_assignments ta on ta.id = a.teacher_assignment_id
      join public.teachers t on t.id = ta.teacher_id
      where a.id = student_marks.assessment_id and t.user_id = auth.uid()
    )
  )
);

drop policy if exists "marks_teacher_update" on public.student_marks;
create policy "marks_teacher_update" on public.student_marks for update to authenticated
using (
  public.current_user_role() = 'director'
  or (
    status in ('draft', 'returned')
    and exists (
      select 1 from public.assessments a
      join public.teacher_assignments ta on ta.id = a.teacher_assignment_id
      join public.teachers t on t.id = ta.teacher_id
      where a.id = student_marks.assessment_id and t.user_id = auth.uid()
    )
  )
)
with check (
  public.current_user_role() = 'director'
  or (
    status in ('draft', 'submitted')
    and exists (
      select 1 from public.assessments a
      join public.teacher_assignments ta on ta.id = a.teacher_assignment_id
      join public.teachers t on t.id = ta.teacher_id
      where a.id = student_marks.assessment_id and t.user_id = auth.uid()
    )
  )
);

-- Audit logs: director read-only
drop policy if exists "audit_director_read" on public.audit_logs;
create policy "audit_director_read" on public.audit_logs for select to authenticated
using (public.current_user_role() = 'director');

-- Seed Grades 9-12 and default settings row
insert into public.grades (id, name, requires_stream, next_grade_id) values
  (12, 'Grade 12', true, null),
  (11, 'Grade 11', true, 12),
  (10, 'Grade 10', false, 11),
  (9, 'Grade 9', false, 10)
on conflict (id) do nothing;

insert into public.school_settings (school_name)
select 'Dedu Secondary School'
where not exists (select 1 from public.school_settings);

-- Private storage buckets
insert into storage.buckets (id, name, public)
values ('student-photos', 'student-photos', false),
       ('official-pdfs', 'official-pdfs', false)
on conflict (id) do nothing;
