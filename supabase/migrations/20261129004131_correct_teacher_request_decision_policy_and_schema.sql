-- Correct the teacher-request RPC to match the live table schema and lock decisions behind the RPC.
CREATE OR REPLACE FUNCTION public.approve_or_decline_teacher_request(p_request_id uuid,p_approve boolean,p_feedback text DEFAULT NULL)
RETURNS public.teacher_requests LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
 v_request public.teacher_requests; v_department_school uuid; v_department_active boolean;
 v_actor_role text; v_actor_school uuid; v_actor_department uuid; v_requester_role text; v_requester_school uuid;
 v_requester_department uuid; v_is_hod boolean; v_updated integer;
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
 IF NOT FOUND THEN RAISE EXCEPTION 'HOD profile not found'; END IF;
 SELECT EXISTS(SELECT 1 FROM public.department_roles dr WHERE dr.department_id=v_request.department_id AND dr.profile_id=(SELECT auth.uid()) AND dr.role='hod') INTO v_is_hod;
 IF NOT v_is_hod OR v_actor_role IS DISTINCT FROM 'teacher' OR v_actor_school IS DISTINCT FROM v_department_school OR v_actor_department IS DISTINCT FROM v_request.department_id THEN
  RAISE EXCEPTION 'Only this department''s HOD can review the request';
 END IF;
 IF p_approve THEN
  IF v_request.requested_by IS NULL OR v_request.requested_by=(SELECT auth.uid()) THEN RAISE EXCEPTION 'A HOD cannot approve their own or an orphaned request'; END IF;
  SELECT p.role,p.school_id,p.department_id INTO v_requester_role,v_requester_school,v_requester_department FROM public.profiles p WHERE p.id=v_request.requested_by FOR UPDATE;
  IF NOT FOUND OR v_requester_role IS DISTINCT FROM 'teacher' THEN RAISE EXCEPTION 'Only an existing teacher account can be assigned through this request'; END IF;
  IF v_requester_school IS DISTINCT FROM v_department_school AND v_requester_school IS DISTINCT FROM '00000000-0000-0000-0000-000000000001'::uuid THEN RAISE EXCEPTION 'Teacher account belongs to a different school'; END IF;
  IF v_requester_department IS NOT NULL AND v_requester_department IS DISTINCT FROM v_request.department_id THEN RAISE EXCEPTION 'Teacher account is already assigned to another department'; END IF;
  IF EXISTS(SELECT 1 FROM public.department_roles dr WHERE dr.profile_id=v_request.requested_by AND dr.department_id<>v_request.department_id) THEN RAISE EXCEPTION 'Teacher account already has a different department membership'; END IF;
 END IF;
 UPDATE public.teacher_requests SET status=CASE WHEN p_approve THEN 'approved' ELSE 'declined' END,hod_id=(SELECT auth.uid()),hod_feedback=p_feedback,hod_decided_at=now()
  WHERE id=p_request_id RETURNING * INTO v_request;
 IF p_approve THEN
  UPDATE public.profiles SET school_id=v_request.school_id,department_id=v_request.department_id WHERE id=v_request.requested_by AND role='teacher';
  GET DIAGNOSTICS v_updated=ROW_COUNT;
  IF v_updated<>1 THEN RAISE EXCEPTION 'Teacher profile changed during approval; refresh and try again'; END IF;
  INSERT INTO public.department_roles(department_id,profile_id,role) VALUES(v_request.department_id,v_request.requested_by,'teacher')
  ON CONFLICT(department_id,profile_id) DO NOTHING;
 END IF;
 IF v_request.requested_by IS NOT NULL THEN
  INSERT INTO public.notifications(user_id,type,title,body,data)
  VALUES(v_request.requested_by,CASE WHEN p_approve THEN 'teacher_request_approved' ELSE 'teacher_request_declined' END,
   CASE WHEN p_approve THEN 'Department request approved' ELSE 'Department request declined' END,
   COALESCE(p_feedback,CASE WHEN p_approve THEN 'Your department request was approved.' ELSE 'Your department request was declined.' END),
   jsonb_build_object('request_id',v_request.id,'department_id',v_request.department_id));
 END IF;
 PERFORM public.log_audit_event((SELECT auth.uid()),NULL,CASE WHEN p_approve THEN 'teacher_request.approved' ELSE 'teacher_request.declined' END,
  'teacher_requests',v_request.id,jsonb_build_object('status','pending'),
  jsonb_build_object('status',v_request.status,'hod_id',(SELECT auth.uid())),CASE WHEN p_approve THEN 'info' ELSE 'warning' END);
 RETURN v_request;
END;
$function$;

DROP POLICY IF EXISTS "Users can create their own request" ON public.teacher_requests;
CREATE POLICY "Teachers can request an active department"
ON public.teacher_requests FOR INSERT TO authenticated
WITH CHECK (
 requested_by=(SELECT auth.uid())
 AND status='pending'
 AND hod_id IS NULL
 AND hod_feedback IS NULL
 AND hod_decided_at IS NULL
 AND EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.role='teacher'
  AND (p.school_id=school_id OR p.school_id='00000000-0000-0000-0000-000000000001'::uuid))
 AND EXISTS(SELECT 1 FROM public.departments d WHERE d.id=department_id AND d.school_id=school_id AND d.is_active IS TRUE)
);
DROP POLICY IF EXISTS "HODs can decide on requests for their department" ON public.teacher_requests;
REVOKE UPDATE ON TABLE public.teacher_requests FROM PUBLIC,anon,authenticated;
