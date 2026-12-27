package do_.linux.lindo.ui

import do_.linux.lindo.core.copy.SearchSortOrder
import kotlin.test.Test
import kotlin.test.assertEquals

class SearchLocalSortTest {
    @Test
    fun newestTopicAndRecentlyViewedUseDiscourseServerOrders() {
        assertEquals("latest_topic", SearchSortOrder.NEWEST_TOPIC.wireOrder)
        assertEquals("read", SearchSortOrder.RECENTLY_VIEWED.wireOrder)
        assertEquals("latest", SearchSortOrder.LATEST.wireOrder)
        assertEquals("views", SearchSortOrder.VIEWS.wireOrder)
    }
}
