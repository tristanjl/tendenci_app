from django.urls import path
from . import views

urlpatterns = [
    path("events/", views.events_json, name="json_events"),

    path("forums/forums/", views.forums_json, name="json_forums"),
    path("forums/topics/", views.topics_json, name="json_topics"),
    path("forums/posts/", views.posts_json, name="json_posts"),
]