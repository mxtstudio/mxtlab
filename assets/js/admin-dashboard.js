import { supabase, getCurrentUserProfile } from '/assets/js/auth.js';

function cell(row, value) {
  const td = document.createElement('td');
  td.textContent = value ?? '';
  td.style.border = '1px solid var(--border)';
  td.style.padding = '6px';
  row.appendChild(td);
  return td;
}

async function signedDocumentLinks(paths) {
  const documents = Array.isArray(paths) ? paths : [];
  const links = document.createDocumentFragment();
  for (const [index, path] of documents.entries()) {
    const { data } = await supabase.storage.from('teacher-applications').createSignedUrl(path, 300);
    if (!data?.signedUrl) continue;
    const link = document.createElement('a');
    link.href = data.signedUrl;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    link.textContent = `Document ${index + 1}`;
    links.appendChild(link);
    if (index < documents.length - 1) links.append(' · ');
  }
  return links;
}

async function loadApplications() {
  const container = document.getElementById('applications-table');
  if (!container) return;

  try {
    const profile = await getCurrentUserProfile();
    if (!profile || profile.role !== 'admin') {
      container.textContent = 'Access denied.';
      return;
    }

    const { data: apps, error } = await supabase
      .from('teacher_applications')
      .select('*')
      .order('created_at', { ascending: false });

    if (error) {
      container.textContent = 'Failed to load applications.';
      return;
    }
    if (!apps?.length) {
      container.textContent = 'No teacher applications.';
      return;
    }

    const table = document.createElement('table');
    table.style.width = '100%';
    table.style.borderCollapse = 'collapse';
    const header = document.createElement('tr');
    for (const label of ['Name', 'Email', 'School', 'Province', 'Subjects', 'Documents', 'Submitted', 'Status', 'Actions']) {
      const th = document.createElement('th');
      th.textContent = label;
      th.style.border = '1px solid var(--border)';
      th.style.padding = '8px';
      header.appendChild(th);
    }
    table.appendChild(header);

    for (const app of apps) {
      const tr = document.createElement('tr');
      cell(tr, app.full_name);
      cell(tr, app.email);
      cell(tr, app.school);
      cell(tr, app.province);
      cell(tr, app.subjects);
      const docs = cell(tr, '');
      docs.appendChild(await signedDocumentLinks(app.documents));
      cell(tr, app.created_at ? new Date(app.created_at).toLocaleString() : '');
      cell(tr, app.status ? app.status.charAt(0).toUpperCase() + app.status.slice(1) : '');

      const actions = cell(tr, '');
      if (app.status === 'pending') {
        const approve = document.createElement('button');
        approve.type = 'button';
        approve.textContent = 'Approve';
        approve.className = 'btn btn-primary';
        approve.addEventListener('click', () => handleDecision(app.id, true, null, approve));

        const reject = document.createElement('button');
        reject.type = 'button';
        reject.textContent = 'Reject';
        reject.className = 'btn btn-danger';
        reject.style.marginLeft = '4px';
        reject.addEventListener('click', () => {
          const note = prompt('Enter rejection reason:');
          if (note === null) return;
          handleDecision(app.id, false, note, reject);
        });
        actions.append(approve, reject);
      }
      table.appendChild(tr);
    }

    container.replaceChildren(table);
  } catch {
    container.textContent = 'Failed to load applications.';
  }
}

async function handleDecision(applicationId, approve, note, button) {
  if (button) button.disabled = true;
  try {
    const { error } = await supabase.rpc('review_teacher_application', {
      p_application_id: applicationId,
      p_approve: approve,
      p_note: note,
    });
    if (error) {
      alert('Failed to review application. Please refresh and try again.');
      return;
    }
    await loadApplications();
  } catch {
    alert('Failed to review application. Please refresh and try again.');
  } finally {
    if (button) button.disabled = false;
  }
}


async function loadDepartmentSetup(notice = '') {
  const status = document.getElementById('department-setup-status');
  const container = document.getElementById('department-setup-list');
  if (!status || !container) return;
  status.textContent = notice || 'Loading departments and approved teacher accounts…';
  try {
    const profile = await getCurrentUserProfile();
    if (!profile || profile.role !== 'admin') {
      status.textContent = 'Access denied.';
      container.replaceChildren();
      return;
    }
    const [departmentResult, schoolResult, teacherResult, studentResult] = await Promise.all([
      supabase.from('departments').select('id,name,display_name,school_id,is_active,head_of_department_id').eq('is_active', true).order('name'),
      supabase.from('schools').select('id,name').order('name'),
      supabase.from('profiles').select('id,full_name,school_id,department_id').eq('role', 'teacher').order('full_name'),
      supabase.from('profiles').select('id,school_id').eq('role', 'student'),
    ]);
    const failure = departmentResult.error || schoolResult.error || teacherResult.error || studentResult.error;
    if (failure) throw failure;
    const departments = departmentResult.data || [];
    const schools = schoolResult.data || [];
    const teachers = teacherResult.data || [];
    const students = studentResult.data || [];
    const schoolNames = new Map(schools.map(school => [school.id, school.name]));
    if (!departments.length) {
      container.textContent = 'No active departments are configured.';
      status.textContent = 'Department setup is available when an active department exists.';
      return;
    }
    const fragment = document.createDocumentFragment();
    for (const department of departments) {
      const schoolName = schoolNames.get(department.school_id) || 'Unmapped school';
      const departmentName = department.display_name || department.name || 'Department';
      const eligibleTeachers = teachers.filter(teacher => !teacher.department_id || teacher.department_id === department.id);
      const currentHead = teachers.find(teacher => teacher.id === department.head_of_department_id);
      const currentMembers = teachers.filter(teacher => teacher.department_id === department.id);
      const sameSchoolStudents = students.filter(student => student.school_id === department.school_id).length;
      const card = document.createElement('article');
      card.style.cssText = 'border:1px solid var(--border);border-radius:10px;padding:16px;margin:14px 0;background:var(--background)';
      const heading = document.createElement('h3');
      heading.textContent = departmentName;
      card.appendChild(heading);
      const summary = document.createElement('p');
      summary.textContent = 'School: ' + schoolName + ' · HOD: ' + (currentHead?.full_name || 'Not assigned') + ' · Department teachers: ' + currentMembers.length + ' · Students linked to school: ' + sameSchoolStudents;
      card.appendChild(summary);
      const members = document.createElement('p');
      members.textContent = currentMembers.length
        ? 'Current teacher accounts: ' + currentMembers.map(teacher => (teacher.full_name || 'Unnamed') + ' (' + (schoolNames.get(teacher.school_id) || 'No school association') + ')').join(', ')
        : 'No teacher accounts are assigned to this department yet.';
      card.appendChild(members);
      const form = document.createElement('form');
      form.style.cssText = 'display:flex;flex-wrap:wrap;gap:10px;align-items:end;margin-top:12px';
      const teacherLabel = document.createElement('label');
      teacherLabel.textContent = 'Approved teacher account';
      teacherLabel.style.cssText = 'display:flex;flex-direction:column;gap:5px;min-width:240px;flex:1';
      const teacherSelect = document.createElement('select');
      teacherSelect.required = true;
      teacherSelect.style.cssText = 'padding:10px;border:1px solid var(--border);border-radius:8px;background:var(--background);color:inherit';
      const placeholder = document.createElement('option');
      placeholder.value = '';
      placeholder.textContent = eligibleTeachers.length ? 'Select a teacher' : 'No eligible teacher accounts';
      teacherSelect.appendChild(placeholder);
      for (const teacher of eligibleTeachers) {
        const option = document.createElement('option');
        option.value = teacher.id;
        option.textContent = (teacher.full_name || 'Unnamed') + ' · ' + (schoolNames.get(teacher.school_id) || 'No school') + ' · ' + teacher.id.slice(0, 8);
        teacherSelect.appendChild(option);
      }
      teacherLabel.appendChild(teacherSelect);
      const roleLabel = document.createElement('label');
      roleLabel.textContent = 'Department role';
      roleLabel.style.cssText = 'display:flex;flex-direction:column;gap:5px;min-width:150px';
      const roleSelect = document.createElement('select');
      roleSelect.style.cssText = 'padding:10px;border:1px solid var(--border);border-radius:8px;background:var(--background);color:inherit';
      for (const pair of [['teacher', 'Teacher'], ['hod', 'Head of Department']]) {
        const option = document.createElement('option');
        option.value = pair[0];
        option.textContent = pair[1];
        roleSelect.appendChild(option);
      }
      roleLabel.appendChild(roleSelect);
      const submit = document.createElement('button');
      submit.type = 'submit';
      submit.className = 'btn btn-primary';
      submit.textContent = 'Save assignment';
      submit.disabled = eligibleTeachers.length === 0;
      const feedback = document.createElement('p');
      feedback.setAttribute('role', 'status');
      feedback.style.cssText = 'flex-basis:100%;margin:4px 0 0';
      form.append(teacherLabel, roleLabel, submit, feedback);
      form.addEventListener('submit', async event => {
        event.preventDefault();
        const selected = eligibleTeachers.find(teacher => teacher.id === teacherSelect.value);
        if (!selected) return;
        const role = roleSelect.value;
        const roleName = role === 'hod' ? 'Head of Department' : 'department teacher';
        const confirmation = 'Assign ' + (selected.full_name || 'this teacher') + ' (' + selected.id.slice(0, 8) + ') as ' + roleName + ' for ' + departmentName + ' at ' + schoolName + '? Their school affiliation will be set to ' + schoolName + '.';
        if (!confirm(confirmation)) return;
        submit.disabled = true;
        submit.textContent = 'Saving…';
        feedback.textContent = '';
        const { error } = await supabase.rpc('admin_assign_teacher_to_department', {
          _profile_id: selected.id,
          _department_id: department.id,
          _dept_role: role,
        });
        if (error) {
          feedback.textContent = error.message || 'Assignment failed. Refresh and try again.';
          submit.disabled = false;
          submit.textContent = 'Save assignment';
          return;
        }
        await loadDepartmentSetup('Department assignment saved.');
      });
      card.appendChild(form);
      fragment.appendChild(card);
    }
    container.replaceChildren(fragment);
    if (!notice) status.textContent = departments.length + ' active departments · ' + teachers.length + ' approved teacher accounts loaded.';
  } catch (error) {
    status.textContent = error?.message || 'Failed to load department setup.';
    container.replaceChildren();
  }
}

window.addEventListener('load', () => { loadApplications(); loadDepartmentSetup(); });
