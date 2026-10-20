"""Build the versioned NAS catalog from locally extracted official LexUZ tables.

Input: UTF-8 <document>.tables.json created from #divCont tables (not book OCR).
The immutable generated asset is used offline; runtime never scrapes legislation.
"""

import argparse
import hashlib
import json
import re
from pathlib import Path


def accounts(rows):
    result, group, group_type = [], None, None
    for row in rows:
        if len(row) < 2 or not re.fullmatch(r"\d{3,4}", row[0]) or not row[1]:
            continue
        code, name = row[:2]
        kind = row[2] if len(row) > 2 else ""
        if len(code) == 3:
            kind = "BT"
            parent = None
        elif code.endswith("00"):
            group, group_type = code, kind
            parent = None
        else:
            parent = group
            kind = kind or group_type
        if kind not in {"A", "P", "KA", "KP", "T", "BT"}:
            raise ValueError(f"Missing type: {code}")
        normal = "D" if kind in {"A", "KP", "BT"} else "C"
        if kind == "T":
            normal = "D" if code[:2] in {"91", "92", "94", "96", "98"} or code in {"9040", "9050", "9720"} else "C"
        result.append(dict(code=code, name=name, kind=kind, normal=normal, parent=parent,
                           postable=len(code) == 3 or not code.endswith("00")))
    return result


def report_rows(rows):
    return [dict(code=r[1], name=r[0]) for r in rows if len(r) > 1 and re.fullmatch(r"\d{3}", r[1])]


def build(source):
    def tables(key):
        return json.loads((source / f"{key}.tables.json").read_text())

    versions = []
    for key, start, end in [("chart21-2025-01", "2025-01-01", "2025-09-23"),
                            ("chart21-2025-09", "2025-09-24", "2026-03-15"),
                            ("chart21", "2026-03-16", "2026-12-31")]:
        versions.append(dict(effective_from=start, effective_to=end,
                             accounts=accounts(tables(key)[0]["rows"])))
    official = tables("reports3567")
    forms = {k: report_rows(official[n]["rows"]) for k, n in
             [("balance", 1), ("profit", 5), ("equity", 8), ("cash_flow", 11), ("fx_cash", 12)]}
    for row in forms['profit']:
        code = row['code']
        row['presentation'] = ('INCOME' if code in {'010','090','110','120','130','140','150','160'}
                               else 'EXPENSE' if code in {'020','040','050','060','070','170','180','190','200','210','250','260'} else 'NET')
    # D-C signed balances. Group selectors expand to posting accounts, never to a group posting.
    balance = {
        "010": [("0100",1),("0300",1)], "011":[("0200",-1)],
        "020":[("0400",1)], "021":[("0500",-1)],
        "040":[("0610",1)], "050":[("0620",1)], "060":[("0630",1)],
        "070":[("0640",1)], "080":[("0690",1)], "090":[("0700",1)],
        "100":[("0800",1)], "110":[(x,1) for x in ["0910","0920","0930","0940"]],
        "120":[(x,1) for x in ["0950","0960","0990"]],
        "150":[(x,1) for x in ["1000","1100","1500","1600"]],
        "160":[(x,1) for x in ["2000","2100","2300","2700"]],
        "170":[("2800",1)], "180":[("2900",1)],
        "190":[("3100",1)], "200":[("3200",1)],
        "220":[("4000",1),("4900",1)], "230":[("4110",1)],
        "240":[("4120",1)], "250":[("4200",1)], "260":[("4300",1)],
        "270":[("4400",1)], "280":[("4500",1)], "290":[("4600",1)],
        "300":[("4700",1)], "310":[("4800",1)], "330":[("5000",1)],
        "340":[("5100",1)], "350":[("5200",1)],
        "360":[(x,1) for x in ["5500","5600","5700"]],
        "370":[("5800",1)], "380":[("5900",1)],
        "410":[("8300",-1)], "420":[("8400",-1)], "430":[("8500",-1)],
        "440":[("8600",1)], "450":[("8700",-1)], "460":[("8800",-1)],
        "470":[("8900",-1)], "500":[("7000",-1)], "510":[("7110",-1)],
        "520":[("7120",-1)], "530":[(x,-1) for x in ["7210","7220","7230"]],
        "540":[("7240",-1)], "550":[("7250",-1),("7290",-1)],
        "560":[("7300",-1)], "570":[("7810",-1)],
        "580":[(x,-1) for x in ["7820","7830","7840"]], "590":[("7900",-1)],
        "610":[("6000",-1)], "620":[("6110",-1)], "630":[("6120",-1)],
        "640":[(x,-1) for x in ["6210","6220","6230"]], "650":[("6240",-1)],
        "660":[("6250",-1),("6290",-1)], "670":[("6300",-1)],
        "680":[("6400",-1)], "690":[("6510",-1)], "700":[("6520",-1)],
        "710":[("6600",-1)], "720":[("6700",-1)], "730":[("6810",-1)],
        "740":[(x,-1) for x in ["6820","6830","6840"]], "750":[("6950",-1)],
        "760":[("6900",-1),("6950",1)],
    }
    sums = {
        "012":[("010",1),("011",-1)], "022":[("020",1),("021",-1)],
        "030":[(x,1) for x in ["040","050","060","070","080"]],
        "130":[(x,1) for x in ["012","022","030","090","100","110","120"]],
        "140":[(x,1) for x in ["150","160","170","180"]],
        "210":[(x,1) for x in ["220","240","250","260","270","280","290","300","310"]],
        "320":[(x,1) for x in ["330","340","350","360"]],
        "390":[(x,1) for x in ["140","190","200","210","320","370","380"]],
        "400":[("130",1),("390",1)],
        "480":[("410",1),("420",1),("430",1),("440",-1),("450",1),("460",1),("470",1)],
        "490":[(x,1) for x in ["500","520","530","540","550","560","570","580","590"]],
        "491":[(x,1) for x in ["500","520","540","560","590"]],
        "600":[(x,1) for x in ["610","630","640","650","660","670","680","690","700","710","720","730","740","750","760"]],
        "601":[(x,1) for x in ["610","630","650","670","680","690","700","710","720","760"]],
        "770":[("490",1),("600",1)], "780":[("480",1),("770",1)],
    }
    profit = {
        "010":[("9000",-1)], "020":[("9100",1)], "050":[("9410",1)],
        "060":[("9420",1)], "070":[("9430",1)], "090":[("9300",-1)],
        "120":[("9520",-1)], "130":[("9530",-1)], "140":[("9550",-1)],
        "150":[("9540",-1)], "160":[(x,-1) for x in ["9510","9560","9590"]],
        "180":[("9610",1)], "190":[], "200":[("9620",1)],
        "210":[("9630",1),("9690",1)], "230":[("9710",-1),("9720",-1)],
        "250":[("9810",1)], "260":[("9820",1)],
    }
    profit_sums={
        "030":[("010",1),("020",-1)], "040":[(x,1) for x in ["050","060","070"]],
        "100":[("030",1),("040",-1),("090",1)],
        "110":[(x,1) for x in ["120","130","140","150","160"]],
        "170":[(x,1) for x in ["180","190","200","210"]],
        "220":[("100",1),("110",1),("170",-1)], "240":[("220",1),("230",1)],
        "270":[("240",1),("250",-1),("260",-1)],
    }
    # 9690 financial lease interest needs a line-level reporting analytic to distinguish row 190.
    for form, terms, formulas in [("balance",balance,sums),("profit",profit,profit_sums)]:
        for row in forms[form]:
            code=row["code"]
            if code in terms:row["accounts"]=terms[code]
            if code in formulas:row["formula"]=formulas[code]
    return dict(schema_version=1, verified_at="2026-10-20", supported_until="2026-12-31",
                standard="BHMS-21/3593", report_regulation="3567",
                sources=[dict(name=k,sha256=hashlib.sha256((source/(k+'.html')).read_bytes()).hexdigest())
                         for k in ["chart21-2025-01","chart21-2025-09","chart21","reports3567","policy1","taxcode"]],
                chart_versions=versions, reports=forms)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("source",type=Path)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    data=build(args.source)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(data,ensure_ascii=False,separators=(",",":"))+"\n")
    print(len(data["chart_versions"][-1]["accounts"]),"named accounts; official report rows generated")


if __name__ == "__main__":
    main()
