const esc = (value = '') => String(value).replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[char]));
const lines = value => String(value || '').split('\n').map(item => item.trim()).filter(Boolean);
const field = (label, name, placeholder = '', type = 'text') => `<label class="tp-field"><span>${label}</span><input name="${name}" type="${type}" placeholder="${placeholder}" /></label>`;
const area = (label, name, placeholder = '', rows = 3) => `<label class="tp-field"><span>${label}</span><textarea name="${name}" rows="${rows}" placeholder="${placeholder}"></textarea></label>`;

export function renderProductivityTools(panel, context = {}) {
  if (!panel) return;
  panel.innerHTML = `
    <style>
      .tp-shell{display:grid;gap:18px}.tp-intro{color:var(--ink2);font-size:.9rem;max-width:720px}
      .tp-switch{display:flex;gap:8px;flex-wrap:wrap;border-bottom:1px solid var(--border);padding-bottom:12px}
      .tp-switch button{border:1px solid var(--border);background:var(--surface);color:var(--ink);border-radius:8px;padding:9px 13px;font:600 .84rem var(--font-body);cursor:pointer}
      .tp-switch button[aria-pressed="true"]{background:var(--green-lt);border-color:var(--green);color:var(--green)}
      .tp-form{display:grid;gap:13px;background:var(--surface);border:1px solid var(--border);border-radius:var(--radius-sm);padding:18px}
      .tp-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}
      .tp-field{display:flex;flex-direction:column;gap:5px;font-size:.82rem;color:var(--ink2);min-width:0}
      .tp-field input,.tp-field select,.tp-field textarea{width:100%;box-sizing:border-box;border:1px solid var(--border);border-radius:7px;padding:9px 10px;background:var(--bg);color:var(--ink);font: .9rem var(--font-body)}
      .tp-actions{display:flex;gap:9px;flex-wrap:wrap}.tp-btn{border:1px solid var(--border);border-radius:8px;padding:9px 14px;background:var(--surface);color:var(--ink);font:600 .84rem var(--font-body);cursor:pointer}
      .tp-btn-primary{background:var(--green);color:#fff;border-color:var(--green)}.tp-preview{border:1px dashed var(--border);border-radius:8px;padding:16px;color:var(--ink2);font-size:.88rem}
      .tp-preview h3{color:var(--ink);margin:0 0 10px}.tp-note{font-size:.78rem;color:var(--ink3)}
      .tp-output{background:#fff;color:#111;padding:26px;max-width:780px;margin:0 auto;font:14px/1.5 Arial,sans-serif}
      .tp-output h1{font-size:22px;margin:0 0 8px}.tp-output h2{font-size:16px;margin:20px 0 6px}.tp-output p{margin:5px 0}.tp-output li{margin:4px 0}
      .tp-output .tp-meta{border-bottom:1px solid #aaa;padding-bottom:10px;margin-bottom:12px}
      @media(max-width:600px){.tp-grid{grid-template-columns:1fr}.tp-form{padding:13px}}
      @media print{
        body.tp-printing *{visibility:hidden!important}
        body.tp-printing #tp-print-area,body.tp-printing #tp-print-area *{visibility:visible!important}
        body.tp-printing #tp-print-area{display:block!important;position:absolute;inset:0;width:100%;max-width:none;margin:0;padding:12mm;box-sizing:border-box;border:0}
        body.tp-printing-guide *{visibility:hidden!important}
        body.tp-printing-guide #tp-teacher-print-area,body.tp-printing-guide #tp-teacher-print-area *{visibility:visible!important}
        body.tp-printing-guide #tp-teacher-print-area{display:block!important;position:absolute;inset:0;width:100%;max-width:none;margin:0;padding:12mm;box-sizing:border-box;border:0}
        @page{size:A4;margin:12mm}
      }
    </style>
    <section class="tp-shell">
      <div><h2>Teaching tools</h2><p class="tp-intro">Prepare classroom-ready documents for any subject and Grade 9–12. Build a lesson plan or an assessment paper, preview it, then print or save it as PDF. Your work is generated in this browser and is not saved to MXT Lab.</p></div>
      <div class="tp-switch" role="group" aria-label="Choose a teaching tool">
        <button type="button" data-tool="lesson" aria-pressed="true">Lesson plan builder</button>
        <button type="button" data-tool="assessment" aria-pressed="false">Assessment paper builder</button>
      </div>
      <div id="tp-tool-form"></div>
      <div id="tp-preview" class="tp-preview" aria-live="polite">Complete the fields and choose Preview document.</div>
    </section>
    <div id="tp-print-area" hidden></div>
    <div id="tp-teacher-print-area" hidden></div>
  `;
  const formHost = panel.querySelector('#tp-tool-form');
  const preview = panel.querySelector('#tp-preview');
  const printArea = panel.querySelector('#tp-print-area');
  const teacherPrintArea = panel.querySelector('#tp-teacher-print-area');
  let activeTool = 'lesson';

  function renderForm() {
    const isLesson = activeTool === 'lesson';
    formHost.innerHTML = `
      <form class="tp-form" id="tp-form">
        <div class="tp-grid">
          ${field('School', 'school', 'School name')}
          ${field('Teacher', 'teacher', 'Teacher name')}
          ${field('Subject', 'subject', 'e.g. Agriculture, Mathematics, English')}
          <label class="tp-field"><span>Grade</span><select name="grade"><option>Grade 9</option><option>Grade 10</option><option>Grade 11</option><option>Grade 12</option></select></label>
          ${field('Class', 'class_name', 'e.g. 9A')}
          ${field('Date', 'date', '', 'date')}
        </div>
        ${field(isLesson ? 'Lesson title / topic' : 'Assessment title', 'title', isLesson ? 'Enter the lesson topic' : 'e.g. Topic Test 1')}
        ${isLesson ? `
          <div class="tp-grid">${field('Duration (minutes)', 'duration', '40', 'number')}${field('Term / week', 'term', 'e.g. Term 1, Week 4')}</div>
          ${area('Learning objectives (one per line)', 'objectives', 'By the end of the lesson, learners should be able to…', 3)}
          ${area('Teaching and learning materials', 'materials', 'List materials or locally available alternatives', 2)}
          ${area('Lesson sequence and activities', 'activities', 'Introduction (… min)\nTeacher activity: …\nLearner activity: …\nConclusion (… min)', 5)}
          ${area('Assessment for learning / checking understanding', 'checking', 'Questions, observation, exercise or exit ticket', 3)}
          ${area('Homework / follow-up', 'homework', 'Optional follow-up task', 2)}
        ` : `
          <div class="tp-grid">${field('Time allowed', 'duration', '40 minutes')}${field('Total marks', 'marks', '40', 'number')}</div>
          ${area('Instructions to candidates', 'instructions', 'Answer all questions. Write clearly.', 2)}
          ${area('Questions (one per line)', 'questions', '1. … [5 marks]\n2. … [10 marks]', 7)}
          ${area('Marking guide / expected answers', 'marking', 'Optional teacher-only marking guide', 5)}
        `}
        <div class="tp-actions"><button class="tp-btn tp-btn-primary" type="submit">Preview document</button><button class="tp-btn" type="reset">Clear fields</button></div>
        <p class="tp-note">Use curriculum outcomes and school assessment requirements to verify the content before issuing it to learners.</p>
      </form>`;
    formHost.querySelector('#tp-form').addEventListener('reset', () => {
      window.setTimeout(() => {
        printArea.hidden = true;
        printArea.innerHTML = '';
        teacherPrintArea.hidden = true;
        teacherPrintArea.innerHTML = '';
        preview.textContent = 'Complete the fields and choose Preview document.';
      }, 0);
    });
    formHost.querySelector('#tp-form').addEventListener('submit', event => {
      event.preventDefault();
      const data = Object.fromEntries(new FormData(event.currentTarget).entries());
      const list = (label, values) => values.length ? `<h2>${label}</h2><ul>${values.map(v => `<li>${esc(v)}</li>`).join('')}</ul>` : '';
      const header = `<h1>${esc(data.title || (isLesson ? 'Lesson plan' : 'Assessment'))}</h1><div class="tp-meta"><p><strong>${esc(data.school)}</strong></p><p>Teacher: ${esc(data.teacher)} · Subject: ${esc(data.subject)} · ${esc(data.grade)} · Class: ${esc(data.class_name)}</p><p>Date: ${esc(data.date)} · ${isLesson ? 'Duration' : 'Time allowed'}: ${esc(data.duration)} ${isLesson ? 'minutes' : ''}</p></div>`;
      let body = '';
      if (isLesson) {
        body = list('Learning objectives', lines(data.objectives)) + list('Teaching and learning materials', lines(data.materials)) + (data.activities ? `<h2>Lesson sequence and activities</h2><p>${esc(data.activities).replace(/\n/g,'<br>')}</p>` : '') + (data.checking ? `<h2>Assessment for learning</h2><p>${esc(data.checking).replace(/\n/g,'<br>')}</p>` : '') + (data.homework ? `<h2>Homework / follow-up</h2><p>${esc(data.homework).replace(/\n/g,'<br>')}</p>` : '');
      } else {
        body = `<p><strong>Instructions:</strong> ${esc(data.instructions)}</p><p><strong>Total marks:</strong> ${esc(data.marks)}</p><ol>${lines(data.questions).map(q => `<li>${esc(q)}</li>`).join('')}</ol>`;
      }
      printArea.innerHTML = `<article class="tp-output">${header}${body}<p style="margin-top:28px;font-size:11px;color:#555">Prepared with MXT Lab · Review and adapt to the approved school curriculum.</p></article>`;
      printArea.hidden = false;
      const hasTeacherGuide = !isLesson && Boolean(String(data.marking || '').trim());
      teacherPrintArea.innerHTML = hasTeacherGuide
        ? `<article class="tp-output"><h1>Teacher copy — marking guide</h1>${header.replace('<h1>', '<h2>').replace('</h1>', '</h2>')}<h2>Expected answers and marking guidance</h2><p>${esc(data.marking).replace(/\n/g,'<br>')}</p><p style="margin-top:28px;font-size:11px;color:#555">Confidential teacher reference · Do not distribute with the student paper.</p></article>`
        : '';
      teacherPrintArea.hidden = !hasTeacherGuide;
      preview.innerHTML = `<h3>Document preview ready</h3><p>${esc(data.title || 'Untitled document')} · ${esc(data.grade)} · ${esc(data.subject)}</p><div class="tp-actions"><button type="button" class="tp-btn tp-btn-primary" id="tp-print">Print student document</button>${hasTeacherGuide ? '<button type="button" class="tp-btn" id="tp-print-guide">Print teacher marking guide</button>' : ''}</div>`;
      preview.querySelector('#tp-print').addEventListener('click', () => {
        document.body.classList.add('tp-printing');
        window.print();
        window.setTimeout(() => document.body.classList.remove('tp-printing'), 500);
      });
      if (hasTeacherGuide) {
        preview.querySelector('#tp-print-guide').addEventListener('click', () => {
          document.body.classList.add('tp-printing-guide');
          window.print();
          window.setTimeout(() => document.body.classList.remove('tp-printing-guide'), 500);
        });
      }
    });
  }
  panel.querySelectorAll('[data-tool]').forEach(button => button.addEventListener('click', () => {
    activeTool = button.dataset.tool;
    panel.querySelectorAll('[data-tool]').forEach(item => item.setAttribute('aria-pressed', String(item === button)));
    printArea.hidden = true;
    printArea.innerHTML = '';
    teacherPrintArea.hidden = true;
    teacherPrintArea.innerHTML = '';
    preview.textContent = 'Complete the fields and choose Preview document.';
    renderForm();
  }));
  renderForm();
}
