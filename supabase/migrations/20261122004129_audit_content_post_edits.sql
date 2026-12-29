create or replace function public.content_log_post_edits()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.title is distinct from old.title
    or new.hook is distinct from old.hook
    or new.script is distinct from old.script
    or new.caption is distinct from old.caption
    or new.call_to_action is distinct from old.call_to_action
    or new.hashtags is distinct from old.hashtags
    or new.format is distinct from old.format
    or new.idea_id is distinct from old.idea_id
    or new.channel_id is distinct from old.channel_id then
    insert into public.content_approval_events (workspace_id, post_id, action, comment, actor_id)
    values (new.workspace_id, new.id, 'updated', 'Se modificó el contenido de la pieza.', auth.uid());
  end if;
  return new;
end;
$$;

drop trigger if exists content_posts_audit_edits on public.content_posts;
create trigger content_posts_audit_edits
after update on public.content_posts
for each row execute function public.content_log_post_edits();