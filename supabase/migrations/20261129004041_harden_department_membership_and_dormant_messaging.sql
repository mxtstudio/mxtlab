-- Initial authorization hardening. The teacher-request RPC is corrected
-- by the immediately following migration 20261129004131.
CREATE OR REPLACE FUNCTION public.assign_department_member(_profile_id uuid,_department_id uuid,_dept_role text,_subjects text[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
 v_actor_id uuid := (SELECT auth.uid()); v_actor_role text; v_actor_school uuid; v_actor_department uuid;
 v_department_school uuid; v_department_active boolean; v_target_role text; v_target_school uuid; v_target_department uuid;
 v_is_admin boolean; v_updated integer;
BEGIN
 IF v_actor_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF _profile_id IS NULL OR _department_id IS NULL THEN RAISE EXCEPTION 'A target profile and department are required'; END IF;
 IF _dept_role IS NULL OR _dept_role NOT IN ('teacher','hod') THEN RAISE EXCEPTION 'Department role must be teacher or hod'; END IF;
 SELECT d.school_id,d.is_active INTO v_department_school,v_department_active FROM public.departments d WHERE d.id=_department_id;
 IF NOT FOUND OR v_department_active IS NOT TRUE THEN RAISE EXCEPTION 'Department not found or inactive'; END IF;
 SELECT p.role,p.school_id,p.department_id INTO v_actor_role,v_actor_school,v_actor_department FROM public.profiles p WHERE p.id=v_actor_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Actor profile not found'; END IF;
 v_is_admin := public.current_role_is_admin();
 IF NOT v_is_admin AND (v_actor_role IS DISTINCT FROM 'teacher' OR v_actor_school IS DISTINCT FROM v_department_school OR v_actor_department IS DISTINCT FROM _department_id OR NOT EXISTS (SELECT 1 FROM public.department_roles dr WHERE dr.department_id=_department_id AND dr.profile_id=v_actor_id AND dr.role='hod')) THEN
  RAISE EXCEPTION 'Only this department''s HOD or an administrator can assign members';
 END IF;
 SELECT p.role,p.school_id,p.department_id INTO v_target_role,v_target_school,v_target_department FROM public.profiles p WHERE p.id=_profile_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Target profile not found'; END IF;
 IF v_target_role IS DISTINCT FROM 'student' THEN RAISE EXCEPTION 'Only an unassigned student account can be promoted to department teacher'; END IF;
 IF v_target_school IS DISTINCT FROM v_department_school THEN RAISE EXCEPTION 'Target account must belong to the department''s school'; END IF;
 IF v_target_department IS NOT NULL OR EXISTS (SELECT 1 FROM public.department_roles dr WHERE dr.profile_id=_profile_id) THEN RAISE EXCEPTION 'Target account is already assigned to a department'; END IF;
 UPDATE public.profiles SET department_id=_department_id,subjects=COALESCE(_subjects,ARRAY[]::text[]),role='teacher'
  WHERE id=_profile_id AND role='student' AND school_id=v_department_school AND department_id IS NULL;
 GET DIAGNOSTICS v_updated=ROW_COUNT;
 IF v_updated<>1 THEN RAISE EXCEPTION 'Target account changed during assignment; refresh and try again'; END IF;
 INSERT INTO public.department_roles(department_id,profile_id,role) VALUES(_department_id,_profile_id,_dept_role);
END;
$function$;

CREATE OR REPLACE FUNCTION public.remove_department_member(_profile_id uuid,_department_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
 v_actor_id uuid := (SELECT auth.uid()); v_actor_role text; v_actor_school uuid; v_actor_department uuid;
 v_department_school uuid; v_target_role text; v_target_school uuid; v_target_department uuid;
 v_is_admin boolean; v_other_memberships integer; v_hod_count integer; v_deleted integer;
BEGIN
 IF v_actor_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF _profile_id IS NULL OR _department_id IS NULL THEN RAISE EXCEPTION 'A target profile and department are required'; END IF;
 SELECT d.school_id INTO v_department_school FROM public.departments d WHERE d.id=_department_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Department not found'; END IF;
 SELECT p.role,p.school_id,p.department_id INTO v_actor_role,v_actor_school,v_actor_department FROM public.profiles p WHERE p.id=v_actor_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Actor profile not found'; END IF;
 v_is_admin := public.current_role_is_admin();
 IF NOT v_is_admin AND (v_actor_role IS DISTINCT FROM 'teacher' OR v_actor_school IS DISTINCT FROM v_department_school OR v_actor_department IS DISTINCT FROM _department_id OR NOT EXISTS (SELECT 1 FROM public.department_roles dr WHERE dr.department_id=_department_id AND dr.profile_id=v_actor_id AND dr.role='hod')) THEN
  RAISE EXCEPTION 'Only this department''s HOD or an administrator can remove members';
 END IF;
 SELECT p.role,p.school_id,p.department_id INTO v_target_role,v_target_school,v_target_department FROM public.profiles p WHERE p.id=_profile_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Target profile not found'; END IF;
 IF v_target_role='admin' THEN RAISE EXCEPTION 'Administrator accounts cannot be removed from department access'; END IF;
 IF v_target_school IS DISTINCT FROM v_department_school OR v_target_department IS DISTINCT FROM _department_id THEN RAISE EXCEPTION 'Target account is not assigned to this department and school'; END IF;
 IF NOT v_is_admin AND _profile_id=v_actor_id THEN
  SELECT count(*) INTO v_hod_count FROM public.department_roles dr WHERE dr.department_id=_department_id AND dr.role='hod';
  IF v_hod_count<=1 THEN RAISE EXCEPTION 'Assign another HOD before removing the last HOD account'; END IF;
 END IF;
 DELETE FROM public.department_roles WHERE department_id=_department_id AND profile_id=_profile_id;
 GET DIAGNOSTICS v_deleted=ROW_COUNT;
 IF v_deleted<>1 THEN RAISE EXCEPTION 'Department membership not found'; END IF;
 SELECT count(*) INTO v_other_memberships FROM public.department_roles dr WHERE dr.profile_id=_profile_id;
 UPDATE public.profiles SET department_id=NULL,subjects=ARRAY[]::text[],role=CASE WHEN v_other_memberships>0 THEN v_target_role ELSE 'student' END
  WHERE id=_profile_id AND department_id=_department_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.approve_or_decline_teacher_request(p_request_id uuid,p_approve boolean,p_feedback text DEFAULT NULL)
RETURNS public.teacher_requests LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
 v_request public.teacher_requests; v_department_school uuid; v_department_active boolean;
 v_actor_role text; v_actor_school uuid; v_actor_department uuid; v_requester_role text; v_requester_school uuid;
 v_is_hod boolean; v_updated integer;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
 IF p_request_id IS NULL OR p_approve IS NULL THEN RAISE EXCEPTION 'A request and decision are required'; END IF;
 IF p_feedback IS NOT NULL AND length(p_feedback)>2000 THEN RAISE EXCEPTION 'Feedback must be 2000 characters or fewer'; END IF;
 SELECT * INTO v_request FROM public.teacher_requests tr WHERE tr.id=p_request_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Teacher request not found'; END IF;
 IF v_request.status<>'pending' THEN RAISE EXCEPTION 'This request has already been reviewed'; END IF;
 SELECT d.school_id,d.is_active INTO v_department_school,v_department_active FROM public.departments d WHERE d.id=v_request.department_id;
 IF NOT FOUND OR v_department_active IS NOT TRUE THEN RAISE EXCEPTION 'Request department not found or inactive'; END IF;
 IF v_request.school_id IS DISTINCT FROM v_department_school THEN RAISE EXCEPTION 'Request school does not match the selected department'; END IF;
 SELECT p.role,p.school_id,p.department_id INTO v_actor_role,v_actor_school,v_actor_department FROM public.profiles p WHERE p.id=(SELECT auth.uid());
 SELECT EXISTS(SELECT 1 FROM public.department_roles dr WHERE dr.department_id=v_request.department_id AND dr.profile_id=(SELECT auth.uid()) AND dr.role='hod') INTO v_is_hod;
 IF NOT v_is_hod OR v_actor_role IS DISTINCT FROM 'teacher' OR v_actor_school IS DISTINCT FROM v_department_school OR v_actor_department IS DISTINCT FROM v_request.department_id THEN
  RAISE EXCEPTION 'Only this department''s HOD can review the request';
 END IF;
 IF p_approve THEN
  IF v_request.requested_by IS NULL OR v_request.requested_by=(SELECT auth.uid()) THEN RAISE EXCEPTION 'A HOD cannot approve their own or an orphaned request'; END IF;
  SELECT p.role,p.school_id INTO v_requester_role,v_requester_school FROM public.profiles p WHERE p.id=v_request.requested_by FOR UPDATE;
  IF NOT FOUND OR v_requester_role IS DISTINCT FROM 'teacher' THEN RAISE EXCEPTION 'Only an existing teacher account can be assigned through this request'; END IF;
  IF v_requester_school IS DISTINCT FROM v_department_school AND v_requester_school IS DISTINCT FROM '00000000-0000-0000-0000-000000000001'::uuid THEN RAISE EXCEPTION 'Teacher account belongs to a different school'; END IF;
 END IF;
 UPDATE public.teacher_requests SET status=CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,hod_id=(SELECT auth.uid()),feedback=p_feedback,updated_at=now()
  WHERE id=p_request_id RETURNING * INTO v_request;
 IF p_approve THEN
  UPDATE public.profiles SET school_id=v_request.school_id,department_id=v_request.department_id WHERE id=v_request.requested_by AND role='teacher';
  GET DIAGNOSTICS v_updated=ROW_COUNT;
  IF v_updated<>1 THEN RAISE EXCEPTION 'Teacher profile changed during approval; refresh and try again'; END IF;
  INSERT INTO public.department_roles(department_id,profile_id,role) VALUES(v_request.department_id,v_request.requested_by,'teacher') ON CONFLICT(department_id,profile_id) DO NOTHING;
 END IF;
 IF v_request.requested_by IS NOT NULL THEN
  INSERT INTO public.notifications(user_id,type,title,body,data)
  VALUES(v_request.requested_by,CASE WHEN p_approve THEN 'teacher_request_approved' ELSE 'teacher_request_rejected' END,
   CASE WHEN p_approve THEN 'Department request approved' ELSE 'Department request declined' END,
   COALESCE(p_feedback,CASE WHEN p_approve THEN 'Your department request was approved.' ELSE 'Your department request was declined.' END),
   jsonb_build_object('request_id',v_request.id,'department_id',v_request.department_id));
 END IF;
 PERFORM public.log_audit_event((SELECT auth.uid()),NULL,CASE WHEN p_approve THEN 'teacher_request.approved' ELSE 'teacher_request.rejected' END,
  'teacher_requests',v_request.id,jsonb_build_object('status','pending'),
  jsonb_build_object('status',v_request.status,'hod_id',(SELECT auth.uid())),CASE WHEN p_approve THEN 'info' ELSE 'warning' END);
 RETURN v_request;
END;
$function$;

DROP POLICY IF EXISTS profiles_insert_self_or_admin ON public.profiles;
CREATE POLICY profiles_insert_self_student_or_admin ON public.profiles FOR INSERT TO authenticated
WITH CHECK (public.current_role_is_admin() OR ((SELECT auth.uid())=id AND role='student' AND department_id IS NULL AND (subjects IS NULL OR cardinality(subjects)=0)));

DO $policy_cleanup$
DECLARE v_policy record;
BEGIN
 FOR v_policy IN SELECT policyname FROM pg_policies WHERE schemaname='public' AND tablename='conversation_members' AND cmd='INSERT'
 LOOP EXECUTE format('DROP POLICY %I ON public.conversation_members',v_policy.policyname); END LOOP;
END;
$policy_cleanup$;
REVOKE INSERT ON TABLE public.conversation_members FROM PUBLIC,anon,authenticated;
COMMENT ON TABLE public.conversation_members IS 'Messaging is dormant. INSERT is revoked until an explicit invitation and participant-authorization workflow is implemented.';
