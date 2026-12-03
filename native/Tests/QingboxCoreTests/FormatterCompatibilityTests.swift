import Foundation
import Testing
@testable import QingboxCore

struct FormatterCompatibilityFixture:Decodable,Sendable,CustomStringConvertible {
    let name:String,type:String,source:String,formatted:String,compact:String
    var description:String{name}
}

private enum FormatterCompatibilityFixtures {
    // 预期由旧版 format-json.ts、format-markup.ts 对同一输入实际执行后保存。
    static let values=try! JSONDecoder().decode([FormatterCompatibilityFixture].self,from:Data(#"""
[
  {
    "name": "JSON大数字指数与重复键",
    "type": "JSON",
    "source": "{\"id\":9007199254740993123456789,\"id\":1e+400,\"negative\":-0,\"decimal\":1.2300}",
    "formatted": "{\n  \"id\": 9007199254740993123456789,\n  \"id\": 1e+400,\n  \"negative\": -0,\n  \"decimal\": 1.2300\n}",
    "compact": "{\"id\":9007199254740993123456789,\"id\":1e+400,\"negative\":-0,\"decimal\":1.2300}"
  },
  {
    "name": "JSON普通顶层字符串",
    "type": "JSON",
    "source": "\"文本\"",
    "formatted": "\"文本\"",
    "compact": "\"文本\""
  },
  {
    "name": "JSON数字字符串",
    "type": "JSON",
    "source": "\"123\"",
    "formatted": "\"123\"",
    "compact": "\"123\""
  },
  {
    "name": "JSON字符串转义",
    "type": "JSON",
    "source": "{\"text\":\"第一行\\n第二行\\\"内容\\\"\",\"path\":\"C:\\\\Users\\\\test\",\"unicode\":\"\\u4e2d\\ud83d\\ude00\"}",
    "formatted": "{\n  \"text\": \"第一行\\n第二行\\\"内容\\\"\",\n  \"path\": \"C:\\\\Users\\\\test\",\n  \"unicode\": \"\\u4e2d\\ud83d\\ude00\"\n}",
    "compact": "{\"text\":\"第一行\\n第二行\\\"内容\\\"\",\"path\":\"C:\\\\Users\\\\test\",\"unicode\":\"\\u4e2d\\ud83d\\ude00\"}"
  },
  {
    "name": "JSON空容器数组",
    "type": "JSON",
    "source": "{\"a\":[{},[],[true,null,2]],\"b\":{}}",
    "formatted": "{\n  \"a\": [\n    {},\n    [],\n    [\n      true,\n      null,\n      2\n    ]\n  ],\n  \"b\": {}\n}",
    "compact": "{\"a\":[{},[],[true,null,2]],\"b\":{}}"
  },
  {
    "name": "JSON只转义无外引号",
    "type": "JSON",
    "source": "{\\\"a\\\":1,\\\"s\\\":\\\"C:\\\\\\\\Users\\\"}",
    "formatted": "{\n  \"a\": 1,\n  \"s\": \"C:\\\\Users\"\n}",
    "compact": "{\"a\":1,\"s\":\"C:\\\\Users\"}"
  },
  {
    "name": "JSON两层转义",
    "type": "JSON",
    "source": "\"\\\"{\\\\\\\"a\\\\\\\":1,\\\\\\\"id\\\\\\\":9007199254740993123}\\\"\"",
    "formatted": "{\n  \"a\": 1,\n  \"id\": 9007199254740993123\n}",
    "compact": "{\"a\":1,\"id\":9007199254740993123}"
  },
  {
    "name": "XML原词法",
    "type": "XML",
    "source": "<?xml version=\"1.0\"?><order id=\"1\"><!-- 订单 --><item name=\"a>b\">苹果</item><empty></empty><note><![CDATA[<x>]]></note><self/></order>",
    "formatted": "<?xml version=\"1.0\"?>\n<order id=\"1\">\n  <!-- 订单 -->\n  <item name=\"a>b\">苹果</item>\n  <empty></empty>\n  <note>\n    <![CDATA[<x>]]>\n  </note>\n  <self/>\n</order>",
    "compact": "<?xml version=\"1.0\"?><order id=\"1\"><!-- 订单 --><item name=\"a>b\">苹果</item><empty></empty><note><![CDATA[<x>]]></note><self/></order>"
  },
  {
    "name": "XML容错不配对",
    "type": "XML",
    "source": "</a><b><c>x</c>",
    "formatted": "</a>\n<b>\n  <c>x</c>",
    "compact": "</a><b><c>x</c>"
  },
  {
    "name": "HTML原始区",
    "type": "HTML",
    "source": "<div><br><img src=\"a.png\"><pre>  a\n    b</pre><script>\n    if (a < b) {\n      go();\n    }\n</script></div>",
    "formatted": "<div>\n  <br>\n  <img src=\"a.png\">\n  <pre>  a\n    b</pre>\n  <script>\n    if (a < b) {\n      go();\n    }\n  </script>\n</div>",
    "compact": "<div><br><img src=\"a.png\"><pre>  a\n    b</pre><script>\n    if (a < b) {\n      go();\n    }\n</script></div>"
  },
  {
    "name": "HTML5与混合文本",
    "type": "HTML",
    "source": "<main><section data-x=\"a>b\">你好 <b>世界</b> !<video><source src=\"x\"></video></section><script>const t = \"<b>\"; if (a < b) go();</script><style>.x > a::before{content:\"< >\";}</style></main>",
    "formatted": "<main>\n  <section data-x=\"a>b\">\n    你好\n    <b>世界</b>\n    !\n    <video>\n      <source src=\"x\">\n    </video>\n  </section>\n  <script>const t = \"<b>\"; if (a < b) go();</script>\n  <style>.x > a::before{content:\"< >\";}</style>\n</main>",
    "compact": "<main><section data-x=\"a>b\">你好<b>世界</b>!<video><source src=\"x\"></video></section><script>const t = \"<b>\"; if (a < b) go();</script><style>.x > a::before{content:\"< >\";}</style></main>"
  },
  {
    "name": "XML混合内容与实体",
    "type": "XML",
    "source": "<root>hello <b>x</b> &amp; y<item a=\"&#x4E2D;\">&#x41;</item></root>",
    "formatted": "<root>\n  hello\n  <b>x</b>\n  &amp; y\n  <item a=\"&#x4E2D;\">&#x41;</item>\n</root>",
    "compact": "<root>hello<b>x</b>&amp; y<item a=\"&#x4E2D;\">&#x41;</item></root>"
  }
]
"""#.utf8))
}

@Suite struct FormatterCompatibilityTests {
    @Test("JSON与旧版格式化和压缩逐字一致",arguments:FormatterCompatibilityFixtures.values.filter{$0.type=="JSON"})
    func json(_ fixture:FormatterCompatibilityFixture) throws {
        #expect(try TextFormatter.json(fixture.source) == fixture.formatted)
        #expect(try TextFormatter.json(fixture.source,compact:true) == fixture.compact)
    }
    @Test("标记语言保留旧版词法与容错行为",arguments:FormatterCompatibilityFixtures.values.filter{$0.type != "JSON"})
    func markup(_ fixture:FormatterCompatibilityFixture) throws {
        #expect(try TextFormatter.format(fixture.source,type:fixture.type) == fixture.formatted)
        #expect(try TextFormatter.compactMarkup(fixture.source,type:fixture.type) == fixture.compact)
    }
    @Test("JSON深层数组不受Foundation数字和深度限制")
    func deepJSON() throws {
        let source=String(repeating:"[",count:1000)+"0"+String(repeating:"]",count:1000)
        #expect(try TextFormatter.json(source,compact:true) == source)
    }
    @Test("不完整与局部转义JSON继续拒绝而不改写内容")
    func invalidJSON() {
        for source in [#"{a:1}"#,#"{"a":1,}"#,#"[1,]"#,#"{"a":01}"#,#"{"a":1.}"#,#"{"a":1e}"#,#"{"a":NaN}"#,#"{"a":"\x20"}"#,"",#"{"a":true} trailing"#] {
            #expect(throws:(any Error).self){try TextFormatter.json(source)}
        }
    }
    @Test("顶层基础值与内部转义保留原类型")
    func scalars() throws {
        for source in ["{}","[]","null","true","false","123","-0",#""文本""#,#""123""#,#""null""#,#""hello\nworld""#,#""\ud800""#] {
            #expect(try TextFormatter.json(source,compact:true) == source)
        }
        #expect(try TextFormatter.json(" \t\r\n[ 1, { \"a\": [ ] } ]\n",compact:true) == #"[1,{"a":[]}]"#)
    }
    @Test("错误中文行列保持旧版定位")
    func errorPosition() {
        for newline in ["\n","\r\n","\r"] {
            let source=["{",#"  "a": 1,"#,"  bad: 2","}"].joined(separator:newline)
            do {_ = try TextFormatter.json(source);Issue.record("无效JSON不应通过")}
            catch {#expect(error.localizedDescription == "此处不是有效的 JSON 内容（第 3 行，第 3 列）")}
        }
    }
    @Test("不完整JSON的粘贴容错排版保留字符串与注释")
    func looseJSON() throws {
        let source="{a:1, 'b': 'x, {y}', \"c\": [1,2,], // 注释\n d: True /* 块 */}"
        let expected="{\n  a: 1,\n  'b': 'x, {y}',\n  \"c\": [\n    1,\n    2,\n  ],\n  // 注释\n  d: True /* 块 */\n}"
        #expect(try TextFormatter.looseJson(source) == expected)
        #expect(try TextFormatter.looseJson(#"{"a":[1,{"b":2"#) == "{\n  \"a\": [\n    1,\n    {\n      \"b\": 2")
    }
    @Test("转义文档规范化后JSONPath保留大整数")
    func normalizedQuery() throws {
        let source=#""{\"id\":1790000000000000123,\"name\":\"测试\"}""#
        let compact=try TextFormatter.json(source,compact:true)
        #expect(try JSONPathEngine.evaluate(compact,path:"id") == "1790000000000000123")
        #expect(try JSONPathEngine.evaluate(compact,path:"name") == #""测试""#)
    }

}
