from collections import defaultdict

from django.contrib.auth.decorators import login_required
from django.http import JsonResponse
from django.utils import timezone

from tendenci.apps.events.models import Event
from tendenci.apps.forums.models import Forum, Post, Topic, TopicReadTracker
from tendenci.apps.forums.permissions import perms
from tendenci.apps.perms.decorators import is_enabled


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


@is_enabled("events")
@login_required
def registrations_json(request):
    """Logged-in user's registered events."""
    events = (
        Event.objects.filter(
            registration__registrant__email=request.user.email,
            registration__registrant__cancel_dt=None,
        )
        .select_related("place")
        .distinct()
        .order_by("-start_dt")
    )

    items = [
        {
            "id": event.id,
            "title": event.title,
            "startDate": event.start_dt,
            "endDate": event.end_dt,
            "location": event.place.name if event.place else "",
        }
        for event in events
    ]
    return JsonResponse({"registrations": items})