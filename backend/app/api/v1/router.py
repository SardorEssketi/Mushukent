from fastapi import APIRouter

from app.api.v1.routes.adoption_posts import router as adoption_posts_router
from app.api.v1.routes.analytics import router as analytics_router
from app.api.v1.routes.auth import router as auth_router
from app.api.v1.routes.cats import router as cats_router
from app.api.v1.routes.comments import router as comments_router
from app.api.v1.routes.feed import router as feed_router
from app.api.v1.routes.feedback import router as feedback_router
from app.api.v1.routes.forum import router as forum_router
from app.api.v1.routes.friends import router as friends_router
from app.api.v1.routes.health import router as health_router
from app.api.v1.routes.leaderboards import router as leaderboards_router
from app.api.v1.routes.likes import router as likes_router
from app.api.v1.routes.link_previews import router as link_previews_router
from app.api.v1.routes.lost_pets import router as lost_pets_router
from app.api.v1.routes.moderation import router as moderation_router
from app.api.v1.routes.notifications import router as notifications_router
from app.api.v1.routes.places import router as places_router
from app.api.v1.routes.posts import router as posts_router
from app.api.v1.routes.publication_operations import router as publication_operations_router
from app.api.v1.routes.reports import router as reports_router
from app.api.v1.routes.users import router as users_router
from app.api.v1.routes.views import router as views_router

api_v1_router = APIRouter()
api_v1_router.include_router(health_router, tags=["health"])
api_v1_router.include_router(auth_router, tags=["auth"])
api_v1_router.include_router(users_router, tags=["users"])
api_v1_router.include_router(friends_router, tags=["friends"])
api_v1_router.include_router(cats_router, tags=["cats"])
api_v1_router.include_router(posts_router, tags=["posts"])
api_v1_router.include_router(publication_operations_router, tags=["publications"])
api_v1_router.include_router(feed_router, tags=["feed"])
api_v1_router.include_router(comments_router, tags=["comments"])
api_v1_router.include_router(likes_router, tags=["likes"])
api_v1_router.include_router(views_router, tags=["views"])
api_v1_router.include_router(lost_pets_router, tags=["lost-pets"])
api_v1_router.include_router(adoption_posts_router, tags=["adoption-posts"])
api_v1_router.include_router(leaderboards_router, tags=["leaderboards"])
api_v1_router.include_router(reports_router, tags=["reports"])
api_v1_router.include_router(feedback_router, tags=["feedback"])
api_v1_router.include_router(forum_router, tags=["forum"])
api_v1_router.include_router(moderation_router, tags=["moderation"])
api_v1_router.include_router(notifications_router, tags=["notifications"])
api_v1_router.include_router(places_router, tags=["places"])
api_v1_router.include_router(analytics_router, tags=["analytics"])
api_v1_router.include_router(link_previews_router, tags=["link-previews"])
