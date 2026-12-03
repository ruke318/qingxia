import Testing
@testable import QingboxCore

@Suite struct JSONPathTests {
    let input = #"{"items":[{"id":1790000000000000123,"name":"张三","age":28,"enabled":true,"tags":["go"]},{"id":7,"name":"李四","age":17,"enabled":false,"tags":[]},{"id":9,"name":"王五","age":35,"enabled":true,"tags":["js"],"owner":{"id":10}}],"user-name":"测试"}"#
    @Test func 保留原有通配切片递归与大整数() throws {
        #expect(try JSONPathEngine.evaluate(input,path:"items[0].id") == "1790000000000000123")
        #expect(try JSONPathEngine.evaluate(input,path:"items[-1].name") == #""王五""#)
        #expect(try JSONPathEngine.evaluate(input,path:"items[0:2].name") == "[\n  \"张三\",\n  \"李四\"\n]")
        #expect(try JSONPathEngine.evaluate(input,path:"['user-name']") == #""测试""#)
        let recursive = try JSONPathEngine.evaluate(input,path:"..id")
        #expect(recursive.contains("1790000000000000123"))
        #expect(recursive.contains("10"))
    }
    @Test func 保留过滤正则逻辑组合与长度() throws {
        for path in ["items[?(@.age >= 28 && @.enabled == true)].name", "items[?(@.name =~ /^[张王]/)].name", "items[?(@.tags.length > 0)].name"] {
            #expect(try JSONPathEngine.evaluate(input,path:path) == "[\n  \"张三\",\n  \"王五\"\n]")
        }
        #expect(throws:(any Error).self) { try JSONPathEngine.evaluate(input,path:"items[?(@.age > )]") }
    }
}
