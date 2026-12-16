import { supabase } from "./supabaseClient.js";
import { APP_CONFIG } from "./config.js";

const NAME_REGEX = /^[A-Za-z\u1200-\u137F\s'-]{2,60}$/;
const ALLOWED_MIME_TYPES = ["image/jpeg", "image/png", "image/webp"];

function validateNameField(value, label) {
  const cleaned = String(value || "").trim().replace(/\s+/g, " ");
  if (!cleaned) {
    return `${label} is required.`;
  }
  if (!NAME_REGEX.test(cleaned) || !/[A-Za-z\u1200-\u137F]/.test(cleaned)) {
    return `${label} must contain letters only (no numbers or symbols).`;
  }
  return null;
}

function validatePhoneField(value, required, regexPattern) {
  const cleaned = String(value || "").trim();
  if (!cleaned) {
    return required ? "Phone number is required." : null;
  }
  const rx = new RegExp(regexPattern || "^(\\+251|0)9[0-9]{8}$");
  if (!rx.test(cleaned)) {
    return "Phone number does not match the school-approved format.";
  }
  return null;
}

function validateEmailField(value, required) {
  const cleaned = String(value || "").trim();
  if (!cleaned) {
    return required ? "Email address is required." : null;
  }
  const emailRx = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  if (!emailRx.test(cleaned)) {
    return "Enter a valid email address.";
  }
  return null;
}

function validatePhotoFile(file, maxBytes) {
  if (!file) {
    return "Profile photo is required.";
  }
  if (!ALLOWED_MIME_TYPES.includes(file.type)) {
    return "Photo must be JPG, PNG, or WebP.";
  }
  if (file.size <= 0 || file.size > maxBytes) {
    const maxMb = (maxBytes / (1024 * 1024)).toFixed(1);
    return `Photo size must not exceed ${maxMb} MB.`;
  }
  return null;
}

export async function fetchRegistrationConfig() {
  const { data: settings } = await supabase
    .from("school_settings")
    .select("*")
    .limit(1)
    .maybeSingle();

  const { data: years } = await supabase
    .from("academic_years")
    .select("id, label, is_active")
    .order("start_date", { ascending: false });

  const { data: grades } = await supabase
    .from("grades")
    .select("id, name, requires_stream, next_grade_id")
    .order("id", { ascending: true });

  const { data: sections } = await supabase
    .from("sections")
    .select("id, academic_year_id, grade_id, code, capacity, is_active")
    .eq("is_active", true)
    .order("code", { ascending: true });

  return {
    settings: settings || {
      require_mother_name: true,
      require_phone: true,
      require_email: false,
      phone_regex: "^(\\+251|0)9[0-9]{8}$",
      max_photo_bytes: 2097152
    },
    years: years || [],
    grades: grades || [],
    sections: sections || []
  };
}

export async function checkPotentialDuplicate({ firstName, lastName, motherName, phone, email }) {
  const fNorm = String(firstName || "").trim().toLowerCase();
  const lNorm = String(lastName || "").trim().toLowerCase();
  const mNorm = String(motherName || "").trim().toLowerCase();
  const pNorm = String(phone || "").trim();
  const eNorm = String(email || "").trim().toLowerCase();

  const { data: students } = await supabase
    .from("students")
    .select("id, student_code, first_name, last_name, mother_full_name, phone, email");

  const { data: apps } = await supabase
    .from("applications")
    .select("id, first_name, last_name, mother_full_name, phone, email, status");

  const matchStudent = (students || []).find((s) => {
    const sameName =
      String(s.first_name || "").trim().toLowerCase() === fNorm &&
      String(s.last_name || "").trim().toLowerCase() === lNorm;
    const sameMother = mNorm && String(s.mother_full_name || "").trim().toLowerCase() === mNorm;
    const samePhone = pNorm && String(s.phone || "").trim() === pNorm;
    const sameEmail = eNorm && String(s.email || "").trim().toLowerCase() === eNorm;
    return (sameName && sameMother) || (sameName && (samePhone || sameEmail));
  });

  if (matchStudent) {
    return { flagged: true, reason: `Matches existing student ${matchStudent.student_code}` };
  }

  const matchApp = (apps || []).find((a) => {
    const sameName =
      String(a.first_name || "").trim().toLowerCase() === fNorm &&
      String(a.last_name || "").trim().toLowerCase() === lNorm;
    const sameMother = mNorm && String(a.mother_full_name || "").trim().toLowerCase() === mNorm;
    return sameName && sameMother;
  });

  if (matchApp) {
    return { flagged: true, reason: `Matches existing application (${matchApp.status})` };
  }

  return { flagged: false, reason: "No duplicate identity match found." };
}

export async function submitStudentRegistration(payload, file, configBundle) {
  const { settings } = configBundle;
  const errors = [];

  const fnErr = validateNameField(payload.firstName, "First name");
  const lnErr = validateNameField(payload.lastName, "Last name");
  if (fnErr) errors.push(fnErr);
  if (lnErr) errors.push(lnErr);

  if (settings.require_mother_name) {
    const mErr = validateNameField(payload.motherFullName, "Mother's full name");
    if (mErr) errors.push(mErr);
  }

  if (!payload.gender) {
    errors.push("Gender is required.");
  }

  const phErr = validatePhoneField(payload.phone, settings.require_phone, settings.phone_regex);
  if (phErr) errors.push(phErr);

  const emErr = validateEmailField(payload.email, settings.require_email);
  if (emErr) errors.push(emErr);

  const photoErr = validatePhotoFile(file, settings.max_photo_bytes || 2097152);
  if (photoErr) errors.push(photoErr);

  if (!payload.academicYearId) {
    errors.push("Academic year is required.");
  }
  if (!payload.requestedGradeId) {
    errors.push("Requested grade is required.");
  }

  const reqGradeObj = configBundle.grades.find((g) => String(g.id) === String(payload.requestedGradeId));
  if (reqGradeObj?.requires_stream && (!payload.requestedStream || payload.requestedStream === "none")) {
    errors.push("Stream selection (Social Science or Natural Science) is required for Grades 11–12.");
  }

  if (errors.length > 0) {
    return { ok: false, errors };
  }

  const { data: sessionData } = await supabase.auth.getSession();
  const user = sessionData.session?.user;
  if (!user) {
    return { ok: false, errors: ["You must be signed in to submit a registration application."] };
  }

  const safeExt = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
  const storagePath = `${user.id}/${Date.now()}.${safeExt}`;

  const { error: uploadError } = await supabase.storage
    .from("student-photos")
    .upload(storagePath, file, {
      contentType: file.type,
      upsert: false
    });

  if (uploadError) {
    return { ok: false, errors: [`Photo upload failed: ${uploadError.message}`] };
  }

  const dup = await checkPotentialDuplicate({
    firstName: payload.firstName,
    lastName: payload.lastName,
    motherName: payload.motherFullName,
    phone: payload.phone,
    email: payload.email
  });

  const initialStatus = dup.flagged ? "pending_verification" : "awaiting_director_approval";

  const { data: inserted, error: insertError } = await supabase
    .from("applications")
    .insert({
      applicant_user_id: user.id,
      academic_year_id: payload.academicYearId,
      first_name: payload.firstName.trim(),
      last_name: payload.lastName.trim(),
      mother_full_name: payload.motherFullName ? payload.motherFullName.trim() : null,
      gender: payload.gender,
      phone: payload.phone ? payload.phone.trim() : null,
      email: payload.email ? payload.email.trim() : null,
      photo_storage_path: storagePath,
      previous_grade_id: payload.previousGradeId ? Number(payload.previousGradeId) : null,
      requested_grade_id: Number(payload.requestedGradeId),
      preferred_section_id: payload.preferredSectionId || null,
      requested_stream: payload.requestedStream || "none",
      status: initialStatus,
      duplicate_flagged: dup.flagged
    })
    .select("id, status, duplicate_flagged")
    .single();

  if (insertError) {
    return { ok: false, errors: [`Application save failed: ${insertError.message}`] };
  }

  await supabase.from("eligibility_checks").insert({
    application_id: inserted.id,
    status: initialStatus,
    decision_reason: dup.flagged
      ? `Flagged for review: ${dup.reason}`
      : "Initial form validation passed; routed for Director review.",
    checked_by: user.id
  });

  return {
    ok: true,
    application: inserted,
    duplicateReason: dup.reason,
    schoolName: APP_CONFIG.schoolName
  };
}
