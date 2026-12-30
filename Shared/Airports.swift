import Foundation

/// City names, and the four-letter codes weather reports use. An airport missing here still shows, by its code.
enum Airports {
    static func city(_ code: String) -> String { table[code]?.city ?? code }
    static func icao(_ code: String) -> String? { table[code]?.icao }

    private static let table: [String: (icao: String, city: String)] = Dictionary(uniqueKeysWithValues: list.split(whereSeparator: { $0 == "|" || $0.isNewline }).map {
        let parts = $0.split(separator: " ", maxSplits: 2).map(String.init)
        return (parts[0], (parts[1], parts[2]))
    })

    private static let list = """
    CMN GMMN Casablanca|RAK GMMX Marrakech|AGA GMAD Agadir|TNG GMTT Tangier|FEZ GMFF Fez|RBA GMME Rabat|OUD GMFO Oujda|NDR GMMW Nador|OZZ GMMZ Ouarzazate|ERH GMFK Errachidia|EUN GMML Laayoune|VIL GMMH Dakhla|ESU GMMI Essaouira|TTU GMTN Tetouan|AHU GMTA Al Hoceima|BEM GMMD Beni Mellal|OZG GMAZ Zagora|GLN GMAG Guelmim|TTA GMAT Tan-Tan
    CDG LFPG Paris|ORY LFPO Paris|LYS LFLL Lyon|MRS LFML Marseille|NCE LFMN Nice|TLS LFBO Toulouse|BOD LFBD Bordeaux|NTE LFRS Nantes|SXB LFST Strasbourg|MPL LFMT Montpellier|LIL LFQQ Lille|BRU EBBR Brussels|CRL EBCI Charleroi|AMS EHAM Amsterdam|RTM EHRD Rotterdam|EIN EHEH Eindhoven|LHR EGLL London|LGW EGKK London|STN EGSS London|MAN EGCC Manchester|DUB EIDW Dublin
    MAD LEMD Madrid|BCN LEBL Barcelona|AGP LEMG Malaga|VLC LEVC Valencia|SVQ LEZL Seville|BIO LEBB Bilbao|LPA GCLP Las Palmas|TFN GCXO Tenerife|TFS GCTS Tenerife|LIS LPPT Lisbon|OPO LPPR Porto|FAO LPFR Faro|FCO LIRF Rome|MXP LIMC Milan|LIN LIML Milan|BGY LIME Bergamo|BLQ LIPE Bologna|TRN LIMF Turin|VCE LIPZ Venice|NAP LIRN Naples|PMO LICJ Palermo|CTA LICC Catania
    FRA EDDF Frankfurt|MUC EDDM Munich|DUS EDDL Dusseldorf|BER EDDB Berlin|HAM EDDH Hamburg|CGN EDDK Cologne|STR EDDS Stuttgart|ZRH LSZH Zurich|GVA LSGG Geneva|BSL LFSB Basel|VIE LOWW Vienna|PRG LKPR Prague|BUD LHBP Budapest|WAW EPWA Warsaw|CPH EKCH Copenhagen|ARN ESSA Stockholm|OSL ENGM Oslo|GOT ESGG Gothenburg|HEL EFHK Helsinki|ATH LGAV Athens|OTP LROP Bucharest|SOF LBSF Sofia|IST LTFM Istanbul|SAW LTFJ Istanbul|ESB LTAC Ankara|SVO UUEE Moscow|LED ULLI Saint Petersburg|MLA LMML Malta
    ALG DAAG Algiers|ORN DAOO Oran|TUN DTTA Tunis|NBE DTNH Enfidha|TIP HLLT Tripoli|MJI HLLM Tripoli|BEN HLLB Benghazi|CAI HECA Cairo|JED OEJN Jeddah|MED OEMA Medina|RUH OERK Riyadh|DMM OEDF Dammam|DOH OTHH Doha|DXB OMDB Dubai|AUH OMAA Abu Dhabi|SHJ OMSJ Sharjah|KWI OKKK Kuwait|BAH OBBI Bahrain|MCT OOMS Muscat|AMM OJAI Amman|BEY OLBA Beirut|TLV LLBG Tel Aviv
    DSS GOBD Dakar|ABJ DIAP Abidjan|BKO GABS Bamako|OUA DFFD Ouagadougou|NIM DRRN Niamey|CKY GUCY Conakry|FNA GFLL Freetown|ROB GLRB Monrovia|BJL GBYD Banjul|OXB GGOV Bissau|NKC GQNO Nouakchott|NDB GQPP Nouadhibou|LFW DXXX Lome|COO DBBB Cotonou|ACC DGAA Accra|LOS DNMM Lagos|ABV DNAA Abuja|DLA FKKD Douala|NSI FKYS Yaounde|LBV FOOL Libreville|SSG FGSL Malabo|BGF FEFF Bangui|NDJ FTTJ N'Djamena|BZV FCBB Brazzaville|PNR FCPP Pointe-Noire|FIH FZAA Kinshasa|LAD FNLU Luanda|NBJ FNBJ Luanda|RAI GVNP Praia|SID GVAC Sal|NBO HKJK Nairobi|ADD HAAB Addis Ababa|JNB FAOR Johannesburg|CPT FACT Cape Town|MRU FIMP Mauritius
    JFK KJFK New York|EWR KEWR Newark|IAD KIAD Washington|MIA KMIA Miami|BOS KBOS Boston|LAX KLAX Los Angeles|ORD KORD Chicago|YUL CYUL Montreal|YYZ CYYZ Toronto|GRU SBGR Sao Paulo|GIG SBGL Rio de Janeiro|PEK ZBAA Beijing|PKX ZBAD Beijing|PVG ZSPD Shanghai|HKG VHHH Hong Kong|BOM VABB Mumbai|DEL VIDP Delhi
    """
}
