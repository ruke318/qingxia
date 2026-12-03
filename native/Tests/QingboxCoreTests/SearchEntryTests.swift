import Testing
@testable import QingboxCore
@Suite struct SearchEntryTests {
    @Test func 中文精确匹配优先且去重() {
        let exact = SearchEntry(id:"/a",title:"微信",subtitle:"",kind:.application)
        let other = SearchEntry(id:"/b",title:"微信输入法",subtitle:"",kind:.application)
        #expect(SearchEntry.ranked([other,exact,exact],query:"微信").map(\.id) == ["/a","/b"])
    }
    @Test func 插件关键词不混入不匹配结果() {
        let hosts = SearchEntry(id:"hosts",title:"Hosts 切换",subtitle:"",kind:.command,keywords:["域名","host"])
        #expect(SearchEntry.ranked([hosts],query:"域名").count == 1)
        #expect(SearchEntry.ranked([hosts],query:"abc").count == 0)
        #expect(SearchEntry.ranked([hosts],query:"").count == 0)
    }
}
