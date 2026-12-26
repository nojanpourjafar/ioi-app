-- The sender could read their own pending request, and see it vanish on a decline or a block.
-- The app never reads this table; only the one who was asked may.
alter policy read on public.friend_requests using (to_user = (select auth.uid()));
