from django.contrib.auth.decorators import login_required
from django.http import JsonResponse
from django.urls import reverse
from django.utils.translation import gettext as _

from tendenci.apps.perms.decorators import is_enabled

from collections import defaultdict
from django.utils import timezone
from tendenci.apps.forums.models import Post, Topic, Forum, TopicReadTracker
from tendenci.apps.forums.permissions import perms

from tendenci.apps.events.models import Event, Registrant

def _absolute_url(request, obj):
    url = obj.get_absolute_url() if hasattr(obj, "get_absolute_url") else ""
    return request.build_absolute_uri(url) if url else ""

def _unread_counts_for_topics(user, topic_ids):
    if not user.is_authenticated or not topic_ids:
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
    qs = perms.filter_posts(user, Post.objects.all()).select_related("topic", "user")

    topic_param = (request.GET.get("topic") or "").strip()
    resolved_topic = None
    if topic_param:
        if topic_param.isdigit():
            qs = qs.filter(topic_id=int(topic_param))
            resolved_topic = Topic.objects.filter(id=int(topic_param)).first()
        else:
            # Handles full URLs or paths like ".../forums/<slug>/"
            slug = topic_param.rstrip("/").split("/")[-1]
            if slug:
                qs = qs.filter(topic__slug=slug)
                resolved_topic = Topic.objects.filter(slug=slug).first()

    if resolved_topic and user.is_authenticated:
        TopicReadTracker.objects.update_or_create(
            user=user,
            topic=resolved_topic,
            defaults={"time_stamp": timezone.now()},
        )

    posts = list(qs.order_by("-created", "-id"))

    items = [
        {
            "id": post.id,
            "guid": str(post.id),
            "created": post.created.isoformat() if post.created else None,
            "updated": post.updated.isoformat() if getattr(post, "updated", None) else None,
            "url": _absolute_url(request, post),
            "body": post.body,
            "body_text": getattr(post, "body_text", post.body),
            "author": {
                "id": post.user_id,
                "username": post.user.get_username() if post.user else "",
            },
            "topic": {
                "id": post.topic_id,
                "name": post.topic.name,
                "url": _absolute_url(request, post.topic),
            },
            "forum": {
                "id": post.topic.forum_id,
                "name": post.topic.forum.name,
                "url": _absolute_url(request, post.topic.forum),
            },
        }
        for post in posts
    ]

    return JsonResponse(
        {
            "title": str(_("Latest posts on forum")),
            "description": str(_("Latest posts on forum")),
            "link": request.build_absolute_uri(reverse("pybb:index")),
            "posts": items,
        }
    )

@login_required
def topics_json(request):
    user = request.user
    qs = perms.filter_topics(user, Topic.objects.all()).select_related("forum", "user")

    forum_param = (request.GET.get("forum") or "").strip()
    if forum_param:
        if forum_param.isdigit():
            qs = qs.filter(forum_id=int(forum_param))
        else:
            # Handles full URLs or paths like ".../forums/<slug>/"
            slug = forum_param.rstrip("/").split("/")[-1]
            if slug:
                qs = qs.filter(forum__slug=slug)

    topics = list(qs.order_by("-created", "-id"))
    unread_map = _unread_counts_for_topics(user, [t.id for t in topics])

    items = [
        {
            "id": topic.id,
            "guid": str(topic.id),
            "created": topic.created.isoformat() if topic.created else None,
            "updated": topic.updated.isoformat() if getattr(topic, "updated", None) else None,
            "url": _absolute_url(request, topic),
            "title": topic.name,
            "name": topic.name,
            "unreadCount": unread_map.get(topic.id, 0),
            "author": {
                "id": topic.user_id,
                "username": topic.user.get_username() if topic.user else "",
            },
            "forum": {
                "id": topic.forum_id,
                "name": topic.forum.name,
                "url": _absolute_url(request, topic.forum),
            },
        }
        for topic in topics
    ]

    return JsonResponse(
        {
            "title": str(_("Latest topics on forum")),
            "description": str(_("Latest topics on forum")),
            "link": request.build_absolute_uri(reverse("pybb:index")),
            "topics": items,
        }
    )

@login_required
def forums_json(request):
    user = request.user
    forums = list(
        perms.filter_forums(user, Forum.objects.all())
        .order_by("name", "id")
    )

    forum_ids = [f.id for f in forums]
    visible_topics = list(
        perms.filter_topics(user, Topic.objects.filter(forum_id__in=forum_ids))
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
            "category": forum.category.name,
            "url": _absolute_url(request, forum),
            "topicCount": forum.topic_count,
            "unreadCount": forum_unread.get(forum.id, 0),
        }
        for forum in forums
    ]

    return JsonResponse(
        {
            "title": str(_("Forums")),
            "description": str(_("Available forum folders")),
            "link": request.build_absolute_uri(reverse("pybb:index")),
            "forums": items,
        }
    )

@is_enabled('events')
@login_required
def registrations_json(request):
    """ Logged-in user's registered events"""
    events = Event.objects.filter(registration__registrant__email=request.user.email,
                                  registration__registrant__cancel_dt=None).distinct()
    show = request.GET.get('show', 'all')
    events = events.order_by('-start_dt')

    items = [
        {
            "id": event.id,
            "title": event.title,
            "startDate": event.start_dt,
            "endDate": event.end_dt,
            "location" : event.place.name,
        }
        for event in events
    ]

    return JsonResponse(
        {
            "registrations": items,
        }
    )
