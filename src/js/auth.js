import { supabase } from "./supabaseClient.js";
import {
  fetchRegistrationConfig,
  checkPotentialDuplicate,
  submitStudentRegistration
} from "./registration.js";

const form = document.getElementById("login-form");
const emailInput = document.getElementById("login-email");
const passwordInput = document.getElementById("login-password");
const logoutBtn = document.getElementById("btn-logout");
const verifyBtn = document.getElementById("btn-verify-db");
const output = document.getElementById("test-output");
const pill = document.getElementById("env-status");
const titleEl = document.getElementById("school-title");
const greetingEl = document.getElementById("school-greeting");

const navButtons = Array.from(document.querySelectorAll(".nav-item"));
const viewPanels = {
  home: document.getElementById("view-home"),
  register: document.getElementById("view-register"),
  academics: document.getElementById("view-academics"),
  director: document.getElementById("view-director")
};

const regForm = document.getElementById("register-form");
const regYearSelect = document.getElementById("reg-year");
const regFirstName = document.getElementById("reg-first-name");
const regLastName = document.getElementById("reg-last-name");
const regMotherName = document.getElementById("reg-mother-name");
const regGender = document.getElementById("reg-gender");
const regPhone = document.getElementById("reg-phone");
const regEmail = document.getElementById("reg-email");
const regPrevGrade = document.getElementById("reg-prev-grade");
const regReqGrade = document.getElementById("reg-req-grade");
const streamWrapper = document.getElementById("stream-wrapper");
const regStream = document.getElementById("reg-stream");
const regSection = document.getElementById("reg-section");
const regPhoto = document.getElementById("reg-photo");
const photoPreviewBox = document.getElementById("photo-preview-box");
const photoPreviewImg = document.getElementById("photo-preview-img");
const photoPreviewMeta = document.getElementById("photo-preview-meta");
const checkDupBtn = document.getElementById("btn-check-dup");
const regOutput = document.getElementById("reg-output");

let regConfig = null;

function setStatus(text, ok = false) {
  pill.textContent = text;
  pill.className = `status-pill ${ok ? "status-ok" : "status-pending"}`;
}

function switchTab(tabName) {
  Object.entries(viewPanels).forEach(([key, panel]) => {
    panel?.classList.toggle("hidden", key !== tabName);
  });
  navButtons.forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.tab === tabName);
  });
  if (tabName === "register") {
    populateRegistrationForm();
  }
}

navButtons.forEach((btn) => {
  btn.addEventListener("click", () => switchTab(btn.dataset.tab));
});

async function loadSchoolSettings() {
  const { data, error } = await supabase
    .from("school_settings")
    .select("school_name, greeting_text")
    .limit(1)
    .maybeSingle();

  if (!error && data) {
    if (data.school_name) titleEl.textContent = data.school_name;
    if (data.greeting_text) greetingEl.textContent = data.greeting_text;
  }
}

async function populateRegistrationForm() {
  regConfig = await fetchRegistrationConfig();

  regYearSelect.innerHTML = "";
  if (regConfig.years.length === 0) {
    regYearSelect.innerHTML = `<option value="">No academic year configured yet</option>`;
  } else {
    regConfig.years.forEach((y) => {
      const opt = document.createElement("option");
      opt.value = y.id;
      opt.textContent = y.is_active ? `${y.label} (Active)` : y.label;
      if (y.is_active) opt.selected = true;
      regYearSelect.appendChild(opt);
    });
  }

  regPrevGrade.innerHTML = `<option value="">None / Incoming</option>`;
  regReqGrade.innerHTML = "";
  regConfig.grades.forEach((g) => {
    const prevOpt = document.createElement("option");
    prevOpt.value = g.id;
    prevOpt.textContent = g.name;
    regPrevGrade.appendChild(prevOpt);

    const reqOpt = document.createElement("option");
    reqOpt.value = g.id;
    reqOpt.textContent = g.name;
    regReqGrade.appendChild(reqOpt);
  });

  syncStreamAndSections();
}

function syncStreamAndSections() {
  if (!regConfig) return;
  const selectedGradeId = Number(regReqGrade.value);
  const gradeObj = regConfig.grades.find((g) => Number(g.id) === selectedGradeId);
  const needsStream = Boolean(gradeObj?.requires_stream);
  streamWrapper.classList.toggle("hidden", !needsStream);
  if (!needsStream) {
    regStream.value = "none";
  }

  const selectedYearId = regYearSelect.value;
  regSection.innerHTML = `<option value="">Auto / Any Active Section</option>`;
  regConfig.sections
    .filter((s) => String(s.grade_id) === String(selectedGradeId) && (!selectedYearId || s.academic_year_id === selectedYearId))
    .forEach((sec) => {
      const opt = document.createElement("option");
      opt.value = sec.id;
      opt.textContent = `Section ${sec.code} (Cap ${sec.capacity})`;
      regSection.appendChild(opt);
    });
}

regReqGrade?.addEventListener("change", syncStreamAndSections);
regYearSelect?.addEventListener("change", syncStreamAndSections);

regPhoto?.addEventListener("change", () => {
  const file = regPhoto.files?.[0];
  if (!file) {
    photoPreviewBox.classList.add("hidden");
    return;
  }
  const url = URL.createObjectURL(file);
  photoPreviewImg.src = url;
  photoPreviewMeta.textContent = `${file.name} (${file.type || "unknown"}, ${(file.size / 1024).toFixed(1)} KB)`;
  photoPreviewBox.classList.remove("hidden");
});

checkDupBtn?.addEventListener("click", async () => {
  const res = await checkPotentialDuplicate({
    firstName: regFirstName.value,
    lastName: regLastName.value,
    motherName: regMotherName.value,
    phone: regPhone.value,
    email: regEmail.value
  });
  regOutput.innerHTML = `<strong>Duplicate Check:</strong> ${res.flagged ? "FLAGGED" : "CLEAR"} — ${res.reason}`;
});

regForm?.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (!regConfig) {
    regConfig = await fetchRegistrationConfig();
  }

  const file = regPhoto.files?.[0] || null;
  const result = await submitStudentRegistration(
    {
      academicYearId: regYearSelect.value,
      firstName: regFirstName.value,
      lastName: regLastName.value,
      motherFullName: regMotherName.value,
      gender: regGender.value,
      phone: regPhone.value,
      email: regEmail.value,
      previousGradeId: regPrevGrade.value,
      requestedGradeId: regReqGrade.value,
      preferredSectionId: regSection.value,
      requestedStream: regStream.value
    },
    file,
    regConfig
  );

  if (!result.ok) {
    setStatus("Validation Error", false);
    regOutput.innerHTML = `<strong>Fix these items:</strong><br>${result.errors.join("<br>")}`;
    return;
  }

  setStatus("Step 4 OK", true);
  regOutput.innerHTML = [
    `<strong>Application Submitted!</strong> ID: ${result.application.id}`,
    `<strong>Status:</strong> ${result.application.status}`,
    `<strong>Duplicate Flag:</strong> ${result.application.duplicate_flagged ? `Yes (${result.duplicateReason})` : "No"}`
  ].join("<br>");
  regForm.reset();
  photoPreviewBox.classList.add("hidden");
  syncStreamAndSections();
});

async function verifyDatabase() {
  const { data: sessionData, error: sessionErr } = await supabase.auth.getSession();
  if (sessionErr) {
    output.textContent = `Session error: ${sessionErr.message}`;
    setStatus("Auth Error", false);
    return;
  }

  const user = sessionData.session?.user;
  if (!user) {
    output.textContent = "Not signed in yet. Sign in first, then tap Verify Live DB.";
    setStatus("Signed Out", false);
    return;
  }

  const { data: profile, error: profileErr } = await supabase
    .from("profiles")
    .select("role, full_name, is_active")
    .eq("id", user.id)
    .maybeSingle();

  const { data: grades, error: gradesErr } = await supabase
    .from("grades")
    .select("id, name")
    .order("id", { ascending: true });

  if (gradesErr) {
    output.textContent = `Grades query error: ${gradesErr.message}`;
    setStatus("DB Error", false);
    return;
  }

  setStatus("Step 3 OK", true);
  output.innerHTML = [
    `<strong>User:</strong> ${user.email}`,
    `<strong>Profile Role:</strong> ${profileErr ? profileErr.message : (profile?.role ?? "No profile row yet")}`,
    `<strong>Grades Loaded:</strong> ${(grades || []).map((g) => g.name).join(", ")}`
  ].join("<br>");
}

form?.addEventListener("submit", async (event) => {
  event.preventDefault();
  setStatus("Signing In...", false);
  const { error } = await supabase.auth.signInWithPassword({
    email: emailInput.value.trim(),
    password: passwordInput.value
  });

  if (error) {
    output.textContent = `Sign-in failed: ${error.message}`;
    setStatus("Login Failed", false);
    return;
  }

  await loadSchoolSettings();
  await verifyDatabase();
});

logoutBtn?.addEventListener("click", async () => {
  await supabase.auth.signOut();
  output.textContent = "Signed out.";
  setStatus("Signed Out", false);
});

verifyBtn?.addEventListener("click", verifyDatabase);

loadSchoolSettings();
