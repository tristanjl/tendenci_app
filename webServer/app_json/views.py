from collections import defaultdict

from django.contrib.auth.decorators import login_required
from django.http import JsonResponse
from django.utils import timezone
from django.db.models import Exists, OuterRef, Q

from tendenci.apps.events.models import Event, Registrant
from tendenci.apps.forums.models import Forum, Post, Topic, TopicReadTracker
from tendenci.apps.forums.permissions import perms
from tendenci.apps.perms.decorators import is_enabled
from tendenci.apps.perms.utils import get_query_filters

def _event_color(event):
    if event.type and event.type.bg_color:
        color = event.type.bg_color.strip()
        return color if color.startswith("#") else f"#{color}"
    return ""

@is_enabled("events")
@login_required
def events_json(request):
    reg_subquery = Registrant.objects.filter(
        registration__event=OuterRef("pk"),
        email=request.user.email,
        cancel_dt=None,
    )

    view_filters = get_query_filters(request.user, "events.view_event")
    events = (
        Event.objects.annotate(is_registered=Exists(reg_subquery))
        .filter(view_filters | Q(is_registered=True))
        .select_related("place", "type")
        .distinct()
    )

    items = [
        {
            "id": event.id,
            "title": event.title,
            "startDate": event.start_dt.isoformat() if event.start_dt else "",
            "endDate": event.end_dt.isoformat() if event.end_dt else "",
            "allDay": bool(getattr(event, "all_day", False)),
            "location": event.place.name if event.place else "",
            "color": _event_color(event),
            "url": _absolute_url(request, event),
            "registered": event.is_registered,
        }
        for event in events
    ]
    return JsonResponse({"events": items})


def _absolute_url(request, obj):
    url = obj.get_absolute_url() if hasattr(obj, "get_absolute_url") else ""
    return request.build_absolute_uri(url) if url else ""

def _parse_lookup_key(raw):
    value = (raw or "").strip()
    if not value:
        return None, None
    if value.isdigit():
        return int(value), None
    slug = value.rstrip("/").split("/")[-1]
    return None, (slug or None)

def _unread_counts_for_topics(user, topic_ids):
    if not topic_ids:
        return {}

    trackers = dict(
        TopicReadTracker.objects.filter(user=user, topic_id__in=topic_ids)
        .values_list("topic_id", "time_stamp")
    )
    posts = (
        perms.filter_posts(user, Post.objects.filter(topic_id__in=topic_ids))
        .values_list("topic_id", "created")
    )

    unread = defaultdict(int)
    for topic_id, created in posts:
        last_read = trackers.get(topic_id)
        if last_read is None or (created and created > last_read):
            unread[topic_id] += 1
    return unread


@login_required
def posts_json(request):
    user = request.user
    qs = perms.filter_posts(user, Post.objects.all()).select_related("user")

    topic_id, slug = _parse_lookup_key(request.GET.get("topic"))
    resolved_topic = None
    if topic_id is not None:
        qs = qs.filter(topic_id=topic_id)
        resolved_topic = Topic.objects.filter(id=topic_id).first()
    elif slug:
        qs = qs.filter(topic__slug=slug)
        resolved_topic = Topic.objects.filter(slug=slug).first()

    if resolved_topic:
        TopicReadTracker.objects.update_or_create(
            user=user,
            topic=resolved_topic,
            defaults={"time_stamp": timezone.now()},
        )

    items = [
        {
            "id": post.id,
            "author": post.user.get_username() if post.user else "",
            "createdAt": post.created.isoformat() if post.created else "",
            "body": post.body,
        }
        for post in qs.order_by("-created", "-id")
    ]
    return JsonResponse({"posts": items})


@login_required
def topics_json(request):
    user = request.user
    qs = perms.filter_topics(user, Topic.objects.all())

    forum_id, slug = _parse_lookup_key(request.GET.get("forum"))
    if forum_id is not None:
        qs = qs.filter(forum_id=forum_id)
    elif slug:
        qs = qs.filter(forum__slug=slug)

    topics = list(qs.order_by("-created", "-id"))
    unread_map = _unread_counts_for_topics(user, [t.id for t in topics])

    items = [
        {
            "id": topic.id,
            "name": topic.name,
            "url": _absolute_url(request, topic),
            "unreadCount": unread_map.get(topic.id, 0),
        }
        for topic in topics
    ]
    return JsonResponse({"topics": items})


@login_required
def forums_json(request):
    user = request.user
    forums = list(
        perms.filter_forums(user, Forum.objects.all())
        .select_related("category")
        .order_by("name", "id")
    )

    visible_topics = list(
        perms.filter_topics(user, Topic.objects.filter(forum_id__in=[f.id for f in forums]))
        .values_list("id", "forum_id")
    )
    topic_unread = _unread_counts_for_topics(user, [tid for tid, _ in visible_topics])

    forum_unread = defaultdict(int)
    for topic_id, forum_id in visible_topics:
        forum_unread[forum_id] += topic_unread.get(topic_id, 0)

    items = [
        {
            "id": forum.id,
            "title": forum.name,
            "category": forum.category.name if forum.category else "",
            "url": _absolute_url(request, forum),
            "topicCount": forum.topic_count,
            "unreadCount": forum_unread.get(forum.id, 0),
        }
        for forum in forums
    ]
    return JsonResponse({"forums": items})