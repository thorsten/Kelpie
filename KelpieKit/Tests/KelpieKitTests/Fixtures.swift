import Foundation

enum Fixtures {
    /// The shortened real output from SPEC.md 2.2.
    static let hcList = Data(#"""
    {"hidden_finished":0,"terminals":[
     {"address":"t1","agent":"claude-code","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","status":"idle","turn":139,"where":"phpMyFAQ / 1"},
     {"address":"t2","agent":"claude-code","cwd":"/Users/thorsten/htdocs/phpMyFAQ-4.1","state":"live","status":"idle","turn":49,"where":"phpMyFAQ-4.1 / 1"},
     {"address":"t3","agent":"zsh","cwd":"/Users/thorsten/htdocs/www.phpmyfaq.de","state":"live","turn":11,"where":"www.phpmyfaq.de / 1"},
     {"address":"t11","agent":"zsh","cwd":"/Users/thorsten/htdocs/sandbox-watcher","state":"live","turn":0,"where":"Sandbox Watcher / 1"},
     {"address":"t12","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":6,"where":"phpMyFAQ / 3"},
     {"address":"t14","agent":"zsh","cwd":"/Users/thorsten/htdocs/sandbox-watcher","state":"live","turn":0,"where":"handball-trikot-bestellung.de / 1"},
     {"address":"t1f","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":18,"where":"maintenance-agent / 1"},
     {"address":"t1h","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":11,"where":"phpMyFAQ / 2"}
    ]}
    """#.utf8)
}
